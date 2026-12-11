defmodule Fluffy.Playwright.Clock do
  @moduledoc """
  Fake page clock and timers for Playwright sessions, after Playwright's `Clock`.

  Use it through `alias Fluffy.Playwright.Clock` and call `Clock.install/2`,
  `Clock.run_for/3` and so on; the names are too generic to import. Phoenix
  sessions raise `Fluffy.CapabilityError`. See
  [Controlling time](actions.md#controlling-time).
  """

  import Fluffy.Internal.Step, only: [as_step: 2]

  alias Fluffy.Backend
  alias Fluffy.Internal.Step
  alias Fluffy.Options
  alias Fluffy.Session

  @type install_option :: unquote(NimbleOptions.option_typespec(Options.action_schema(:install_clock)))

  @typedoc "A time: epoch milliseconds, a `DateTime` or a string `Date` parses, such as `\"2024-02-02\"`."
  @type time :: integer() | String.t() | DateTime.t()

  @typedoc ~s(A duration: milliseconds or `"ss"`, `"mm:ss"` or `"hh:mm:ss"`.)
  @type ticks :: integer() | String.t()

  @doc playwright_only: true
  @doc """
  Installs fake timers with the clock at `time:`, the current time by default; time
  then flows normally.

  The clock replaces `Date`, `setTimeout`, `setInterval`, `requestAnimationFrame`,
  `performance` and the other timer functions of `Playwright.Clock.install/2` in
  every page of the session, including documents loaded later. Install it before
  visiting the page whose timers a test controls. The other clock functions
  install it if needed.

  ## Options

  Playwright-only options pass through to #{Options.native_reference(:install_clock)}.

  #{NimbleOptions.docs(Options.action_schema(:install_clock))}
  """
  @spec install(Session.t(), [install_option()]) :: Session.t()
  def install(%Session{} = session, options \\ []) do
    as_step Step.title("Clock.install") do
      Fluffy.CapabilityError.require_playwright!(session, :clock, :"Clock.install")
      native = Options.validate_action!(:install_clock, options)
      clock(session, :"Clock.install", &Playwright.Clock.install(&1, native))
    end
  end

  @doc playwright_only: true
  @doc """
  Jumps the clock to `time` and pauses it, firing due timers at most once.

  No timer fires until `run_for/3`, `fast_forward/3`, `pause_at/3` or
  `resume/2`. That includes the application's own timers, such as a LiveView
  `phx-debounce` or a `JS.transition/2`, which defers LiveView's DOM updates
  until it finishes. Fluffy's actions and waits do not rely on page timers.
  Install the clock at an earlier time and visit first, so the page loads with
  running timers. See `Playwright.Clock.pause_at/2`.

  As in Playwright, clock calls have no timeout and take no options.
  """
  @spec pause_at(Session.t(), time(), []) :: Session.t()
  def pause_at(%Session{} = session, time, options \\ []) do
    as_step Step.title("Clock.pause_at", [time]) do
      clock_call(session, :"Clock.pause_at", options, &Playwright.Clock.pause_at(&1, time))
    end
  end

  @doc playwright_only: true
  @doc """
  Advances the clock by `ticks`, firing every timer due on the way.

  `ticks` is milliseconds or a string such as `"30"` (seconds), `"01:30"` or
  `"02:34:10"`. A navigation the timers start is adopted, as after an action.
  See `Playwright.Clock.run_for/2`.

      session
      |> Clock.install(time: ~U[2024-02-02 09:00:00Z])
      |> visit("/spells")
      |> Clock.pause_at(~U[2024-02-02 10:00:00Z])
      |> fill(by_label("Spell"), "Lumos")
      |> Clock.run_for(500)
      |> assert_has(by_text("Lumos found"))
  """
  @spec run_for(Session.t(), ticks(), []) :: Session.t()
  def run_for(%Session{} = session, ticks, options \\ []) do
    as_step Step.title("Clock.run_for", [ticks]) do
      clock_call(session, :"Clock.run_for", options, &Playwright.Clock.run_for(&1, ticks))
    end
  end

  @doc playwright_only: true
  @doc """
  Jumps the clock forward by `ticks`, firing due timers at most once, like a laptop
  waking from sleep.

  Takes `ticks` like `run_for/3`. See `Playwright.Clock.fast_forward/2`.
  """
  @spec fast_forward(Session.t(), ticks(), []) :: Session.t()
  def fast_forward(%Session{} = session, ticks, options \\ []) do
    as_step Step.title("Clock.fast_forward", [ticks]) do
      clock_call(session, :"Clock.fast_forward", options, &Playwright.Clock.fast_forward(&1, ticks))
    end
  end

  @doc playwright_only: true
  @doc """
  Resumes a paused clock; time flows and timers fire again.

  See `Playwright.Clock.resume/1`.
  """
  @spec resume(Session.t(), []) :: Session.t()
  def resume(%Session{} = session, options \\ []) do
    as_step Step.title("Clock.resume") do
      clock_call(session, :"Clock.resume", options, &Playwright.Clock.resume/1)
    end
  end

  @doc playwright_only: true
  @doc """
  Makes `Date` always return `time`, while timers keep running.

  See `Playwright.Clock.set_fixed_time/2`.
  """
  @spec set_fixed_time(Session.t(), time(), []) :: Session.t()
  def set_fixed_time(%Session{} = session, time, options \\ []) do
    as_step Step.title("Clock.set_fixed_time", [time]) do
      clock_call(session, :"Clock.set_fixed_time", options, &Playwright.Clock.set_fixed_time(&1, time))
    end
  end

  @doc playwright_only: true
  @doc """
  Sets the clock's current time without firing timers, such as to test a time-zone
  or daylight saving shift.

  See `Playwright.Clock.set_system_time/2`.
  """
  @spec set_system_time(Session.t(), time(), []) :: Session.t()
  def set_system_time(%Session{} = session, time, options \\ []) do
    as_step Step.title("Clock.set_system_time", [time]) do
      clock_call(session, :"Clock.set_system_time", options, &Playwright.Clock.set_system_time(&1, time))
    end
  end

  defp clock_call(session, operation, options, fun) do
    Fluffy.CapabilityError.require_playwright!(session, :clock, operation)
    Options.validate_untimed!(options)
    clock(session, operation, fun)
  end

  defp clock(session, operation, fun), do: Backend.driver(session, :clock, [operation, fun])
end
