# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestPushNotifier < Minitest::Test
  include AgentHelper

  def setup
    @task  = M::Task.new(id: "t", status: M::TaskStatus.new(state: State::WORKING))
    @store = A2A::Server::PushConfigStore.new
    @store.set("t", M::TaskPushNotificationConfig.new(url: "https://example.com"))
  end


  # Calls the block for each delivery.
  def notifier(&block)
    sender = Object.new
    sender.define_singleton_method(:deliver) { |_config, event| block.call(event) }
    A2A::Server::PushNotifier.new(sender: sender, store: @store)
  end


  def test_events_of_a_task_stay_in_order_when_delivery_is_slow
    seen = []
    slow = notifier do |event|
      sleep(event == 1 ? 0.05 : 0)
      seen << event
    end
    Async { [1, 2, 3].each { |event| slow.call(@task, event) } }.wait
    assert_equal [1, 2, 3], seen
  end


  def test_does_not_wait_for_delivery_inside_a_reactor
    seen = []
    slow = notifier { |event| sleep(0.05) && (seen << event) }
    Async do
      slow.call(@task, 1)
      assert_empty seen
    end.wait
    assert_equal [1], seen
  end


  def test_a_failing_sender_does_not_stop_later_events
    seen = []
    flaky = notifier { |event| event == 1 ? raise("boom") : seen << event }
    Async { [1, 2].each { |event| flaky.call(@task, event) } }.wait
    assert_equal [2], seen
  end


  def test_a_task_event_is_a_snapshot
    seen = []
    slow = notifier { |event| sleep(0.01) && (seen << event.state) }
    Async do
      slow.call(@task, @task)
      @task.complete!
    end.wait
    assert_equal [State::WORKING], seen
  end
end
