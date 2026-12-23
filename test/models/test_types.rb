# frozen_string_literal: true

require "test_helper"

class TestTypes < Minitest::Test
  def test_task_state_terminal
    assert_includes A2A::Models::Types::TaskState::TERMINAL, "TASK_STATE_COMPLETED"
    assert_includes A2A::Models::Types::TaskState::TERMINAL, "TASK_STATE_FAILED"
    assert_includes A2A::Models::Types::TaskState::TERMINAL, "TASK_STATE_CANCELED"
    assert_includes A2A::Models::Types::TaskState::TERMINAL, "TASK_STATE_REJECTED"
  end


  def test_task_state_interrupted
    assert_includes A2A::Models::Types::TaskState::INTERRUPTED, "TASK_STATE_INPUT_REQUIRED"
    assert_includes A2A::Models::Types::TaskState::INTERRUPTED, "TASK_STATE_AUTH_REQUIRED"
  end


  def test_task_state_active
    assert_includes A2A::Models::Types::TaskState::ACTIVE, "TASK_STATE_SUBMITTED"
    assert_includes A2A::Models::Types::TaskState::ACTIVE, "TASK_STATE_WORKING"
  end


  def test_terminal_predicate
    assert A2A::Models::Types::TaskState.terminal?("TASK_STATE_COMPLETED")
    refute A2A::Models::Types::TaskState.terminal?("TASK_STATE_WORKING")
  end


  def test_interrupted_predicate
    assert A2A::Models::Types::TaskState.interrupted?("TASK_STATE_INPUT_REQUIRED")
    refute A2A::Models::Types::TaskState.interrupted?("TASK_STATE_COMPLETED")
  end


  def test_role_constants
    assert_equal "ROLE_USER",  A2A::Models::Types::Role::USER
    assert_equal "ROLE_AGENT", A2A::Models::Types::Role::AGENT
  end
end
