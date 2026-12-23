# frozen_string_literal: true

require "test_helper"

class TestPushConfigStore < Minitest::Test
  def setup
    @store = A2A::Server::PushConfigStore.new
  end


  def config(**) = A2A::Models::TaskPushNotificationConfig.new(url: "https://example.com/cb", **)


  def test_empty
    assert_nil @store.get("t")
    assert_nil @store.get("t", "a")
    assert_nil @store.delete("t", "a")
    assert_equal [], @store.list("t")
  end


  def test_set_fills_in_the_ids
    stored = @store.set("t", config)
    assert_equal "t", stored.task_id
    refute_empty stored.id
    assert_same stored, @store.get("t")
    assert_same stored, @store.get("t", stored.id)
  end


  def test_configs_are_kept_per_task_and_id
    a = @store.set("t", config(id: "a"))
    b = @store.set("t", config(id: "b"))
    @store.set("other", config(id: "a"))
    assert_equal [a, b], @store.list("t")

    replaced = @store.set("t", config(id: "a", token: "new"))
    assert_equal [replaced, b], @store.list("t")
  end


  def test_delete_one_or_all
    %w[a b c].each { |id| @store.set("t", config(id: id)) }
    @store.delete("t", "a")
    assert_equal %w[b c], @store.list("t").map(&:id)
    @store.delete("t")
    assert_empty @store.list("t")
  end
end
