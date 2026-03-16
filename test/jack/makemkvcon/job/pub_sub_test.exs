defmodule Jack.Makemkvcon.Job.PubSubTest do
  use Jack.DataCase, async: true

  alias Jack.Makemkvcon.Job.PubSub
  alias Jack.Makemkvcon.State

  describe "topic/1" do
    test "creates topic from job_id" do
      assert PubSub.topic(123) == "makemkvcon:job:123"
      assert PubSub.topic("abc") == "makemkvcon:job:abc"
    end
  end

  describe "subscribe/unsubscribe" do
    test "subscribes and unsubscribes from job updates" do
      PubSub.subscribe(123)
      assert Process.info(self(), :messages) == {:messages, []}

      PubSub.broadcast_progress(123, State.new(), "test line")

      assert_received {:makemkvcon_progress, 123, %State{}, "test line"}

      PubSub.unsubscribe(123)
    end
  end

  describe "broadcast_progress/3" do
    test "broadcasts progress to subscribers" do
      PubSub.subscribe(456)

      state = State.new()
      PubSub.broadcast_progress(456, state, "PRGV:100,200,500")

      assert_received {:makemkvcon_progress, 456, ^state, "PRGV:100,200,500"}

      PubSub.unsubscribe(456)
    end
  end

  describe "broadcast_complete/2" do
    test "broadcasts completion to subscribers" do
      PubSub.subscribe(789)

      state = State.new()
      PubSub.broadcast_complete(789, state)

      assert_received {:makemkvcon_complete, 789, ^state}

      PubSub.unsubscribe(789)
    end
  end

  describe "broadcast_error/2" do
    test "broadcasts error to subscribers" do
      PubSub.subscribe(999)

      PubSub.broadcast_error(999, "Something went wrong")

      assert_received {:makemkvcon_error, 999, "Something went wrong"}

      PubSub.unsubscribe(999)
    end
  end
end
