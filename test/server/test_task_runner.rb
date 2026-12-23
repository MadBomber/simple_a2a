# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestTaskRunner < Minitest::Test
  include AgentHelper

  def setup
    @storage  = A2A::Storage::Memory.new
    @registry = A2A::Server::BroadcastRegistry.new
    @events   = []
    @task     = M::Task.new(status: M::TaskStatus.new(state: State::SUBMITTED))
  end


  def runner(&)
    A2A::Server::TaskRunner.new(storage: @storage, executor: executor(&), registry: @registry,
                                notifier: ->(_task, event) { @events << event })
  end


  def run_task(resume: false, &) = runner(&).run(task: @task, message: M::Message.user("hi"), resume: resume)


  def test_publishes_what_the_executor_did_not
    run_task { |ctx| ctx.task.complete!(artifacts: [A2A::Models::Artifact.new(parts: [])]) }
    assert_equal [M::TaskArtifactUpdateEvent, M::TaskStatusUpdateEvent], @events.map(&:class)
    assert_same @task, @storage.find(@task.id)
  end


  def test_does_not_repeat_what_the_executor_emitted
    run_task do |ctx|
      artifact = A2A::Models::Artifact.new(parts: [])
      ctx.emit_artifact(artifact)
      ctx.task.complete!(artifacts: [artifact])
      ctx.emit_status
    end
    assert_equal 2, @events.size
  end


  def test_does_not_repeat_artifacts_of_an_earlier_turn
    @task.artifacts = [M::Artifact.new(parts: [])]
    run_task(resume: true) { |ctx| ctx.task.complete! }
    assert_equal [M::TaskStatusUpdateEvent], @events.map(&:class)
  end


  def test_context_class
    seen = []
    [false, true].each { |resume| run_task(resume: resume) { |ctx| seen << ctx.class } }
    assert_equal [A2A::Server::Context, A2A::Server::ResumeContext], seen
  end


  def test_running_only_while_the_executor_runs
    registry = @registry
    during   = nil
    run_task { |ctx| during = registry.find(ctx.task.id) }
    refute_nil during
    refute runner { nil }.running?(@task)
  end


  def test_failure_after_completion_keeps_the_task_completed
    assert_raises(RuntimeError) do
      run_task do |ctx|
        ctx.task.complete!
        raise "too late"
      end
    end
    assert_equal State::COMPLETED, @task.state
    assert_nil @registry.find(@task.id)
  end
end
