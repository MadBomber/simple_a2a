# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestTaskQuery < Minitest::Test
  include AgentHelper

  def task(id, minute, state: State::COMPLETED, context: "c")
    status = M::TaskStatus.new(state: state, timestamp: format("2026-01-01T00:%02d:00.000Z", minute))
    M::Task.new(id: id, context_id: context, status: status,
                artifacts: [M::Artifact.new(parts: [M::Part.text("x")])],
                history: [M::Message.user("1"), M::Message.user("2")])
  end


  def setup
    @tasks = [task("a", 1), task("b", 3, state: State::WORKING), task("c", 2, context: "other"),
              task("d", 3)]
  end


  def query(**params)
    A2A::Server::TaskQuery.new(params.transform_keys(&:to_s)).call(@tasks)
  end


  def ids(result) = result["tasks"].map { |hash| hash["id"] }


  def test_newest_first
    assert_equal %w[b d c a], ids(query)
  end


  def test_filters
    assert_equal %w[c], ids(query(contextId: "other"))
    assert_equal %w[b], ids(query(status: State::WORKING))
    assert_equal %w[b d c], ids(query(statusTimestampAfter: "2026-01-01T00:02:00Z"))
    assert_equal %w[b d c a], ids(query(contextId: "", status: "", pageToken: ""))
  end


  def test_pages_cover_everything_once
    first  = query(pageSize: 1)
    second = query(pageSize: 2, pageToken: first["nextPageToken"])
    third  = query(pageSize: 2, pageToken: second["nextPageToken"])
    assert_equal([%w[b], %w[d c], %w[a]], [first, second, third].map { |page| ids(page) })
    assert_equal "", third["nextPageToken"]
    assert_equal([1, 2, 1], [first, second, third].map { |page| page["pageSize"] })
    assert_equal [4], [first, second, third].map { |page| page["totalSize"] }.uniq
  end


  def test_artifacts_and_history
    refute query["tasks"].first.key?("artifacts")
    assert query(includeArtifacts: true)["tasks"].first.key?("artifacts")
    assert_equal 1, query(historyLength: 1)["tasks"].first["history"].size
  end


  def test_unreadable_timestamps_sort_last
    @tasks.unshift(M::Task.new(id: "z", status: M::TaskStatus.new(state: State::WORKING, timestamp: "??")))
    assert_equal "z", ids(query).last
  end


  def test_invalid_parameters
    [{ pageSize: 0 }, { pageSize: 101 }, { pageSize: "5" }, { historyLength: -1 }, { status: "working" },
     { statusTimestampAfter: "yesterday" }, { statusTimestampAfter: 5 },
     { pageToken: "!!" }, { pageToken: "WzFd" }].each do |params|
      error = assert_raises(A2A::JsonRpc::InvalidParamsError, params.inspect) { query(**params) }
      assert_equal params.keys.first.to_s, error.field
    end
  end
end
