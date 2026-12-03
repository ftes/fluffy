defmodule Fluffy.Conformance.LiveRetryTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  # Firefox dispatches input for one page of the shared browser at a time, so
  # with many parallel cases an action can queue behind others for seconds.
  @action_timeout 5_000

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "enabled waits for an absent button to appear with #{driver}", %{driver: driver} do
      button = by_role(:button, name: "Appearing action")

      driver
      |> start_session()
      |> visit("/live/action-retries")
      |> assert(count(button, 0))
      |> click(by_role(:button, name: "Release appearing button"))
      |> assert(enabled(button), timeout: @action_timeout)
    end

    @tag driver: driver
    test "waits for an asynchronous Live render with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session
      |> visit("/live/async?delay=40")
      |> assert("Status: ready" |> by_text() |> visible(), timeout: 1_000)
      |> assert(:button |> by_role(name: "Appeared") |> count(1), timeout: 1_000)
    end

    @tag driver: driver
    test "waits for an actionable Live target before clicking with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session
      |> visit("/live/async?delay=40")
      |> click(by_role(:button, name: "Appeared"), timeout: @action_timeout)
      |> assert("Activated" |> by_text() |> visible(), timeout: @action_timeout)
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "control expectations wait for the owl to deliver their target with #{driver}", %{driver: driver} do
      recipient = by_css("#recipient")
      seal = by_css("#sealed")
      supplies = by_css("#supplies")

      read_letter = by_role(:button, name: "Read the letter")

      for {locator, expectation, negated?} <- [
            {read_letter, enabled(read_letter), false},
            {recipient, editable(recipient), false},
            {seal, checked(seal), false},
            {seal, checked(seal, checked: false), true},
            {recipient, value(recipient, "Harry"), false},
            {supplies, values(supplies, ["wand", "robes"]), false},
            {supplies, values(supplies, []), true}
          ] do
        topic = "owlery-#{System.unique_integer([:positive])}"
        session = driver |> start_session() |> visit("/live/owlery?topic=#{topic}")
        assert(session, count(locator, 0))
        assert_after_owl(driver, session, expectation, topic, negated?)
        assert(session, count(locator, 1))
      end
    end
  end

  defp assert_after_owl(:playwright, session, expectation, topic, negated?) do
    {:ok, _timer} = :timer.apply_after(100, Phoenix.PubSub, :broadcast, [Fluffy.TestPubSub, topic, :owl])
    run = assertion(negated?)
    run.(session, expectation, timeout: @action_timeout)
  end

  defp assert_after_owl(:phoenix, session, expectation, topic, negated?) do
    caller = self()
    matcher = {Fluffy.Driver.Phoenix.ClientDOM.Expectation, :evaluate, 2}
    run = assertion(negated?)

    # Only the owl can mount the control. Release it after this assertion's first
    # unsuccessful evaluation, even if the test process is paused before the assertion.
    release =
      Task.async(fn ->
        assert_receive {:trace, ^caller, :return_from, ^matcher, {^negated?, _actual}}, 5_000
        Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, :owl)
      end)

    trace = :trace.session_create(:missing_control, release.pid, [])

    try do
      1 = :trace.function(trace, matcher, [{:_, [], [{:return_trace}]}], [])
      1 = :trace.process(trace, caller, true, [:call, :arity])
      run.(session, expectation, timeout: @action_timeout)
      assert :ok = Task.await(release)
    after
      :trace.session_destroy(trace)
    end
  end

  defp assertion(false), do: &Fluffy.Assert.assert/3
  defp assertion(true), do: &Fluffy.Assert.refute/3

  test "a Live timeout reports the latest rendered text" do
    session = start_session(:phoenix)

    error =
      assert_raise ExUnit.AssertionError, fn ->
        session
        |> visit("/live/async?delay=20")
        |> assert("Status: impossible" |> by_text() |> visible(), timeout: 300)
      end

    assert error.message =~ "Status: impossible"
    assert error.message =~ "No element matched."
    assert error.message =~ "Status: ready"
    refute error.message =~ "Status: waiting"
  end

  test "a missing Live click suggests button names from the final render" do
    session = :phoenix |> start_session() |> visit("/live/async?delay=40")
    locator = by_role(:button, "Expelliarmus")
    error = assert_raise Fluffy.OperationError, fn -> click(session, locator, timeout: 300) end

    assert %Fluffy.StrictnessError{locator: ^locator, candidates: []} = error.cause
    assert error.message =~ ~s(Other button names in scope: "Appeared")
  end

  test "Live locator strictness is terminal rather than retried" do
    session = :phoenix |> start_session() |> visit("/live/fluffy")
    started_at = System.monotonic_time(:millisecond)

    assert_raise Fluffy.OperationError, fn ->
      click(
        session,
        by_role(:button, name: "Rouse guardian head", exact: true),
        timeout: 500
      )
    end

    assert System.monotonic_time(:millisecond) - started_at < 250
  end
end
