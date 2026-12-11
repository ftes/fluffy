defmodule Fluffy.Assert do
  @moduledoc """
  ExUnit-style assertions for Fluffy sessions.

  Use this module after `use Playwright.Test` to replace the conflicting `assert/2` and
  `refute/2` imports:

      use ExUnit.Case
      use Playwright.Test
      use Fluffy.Assert

      import Fluffy
      import Fluffy.Locator

  Inside a test with an initialized session:

      session
      |> assert_has(by_text("Creature registered"))
      |> refute(page_title("Error"))

  Locator constructors take a locator. Page constructors target the active page.
  `pass/2` and `poll/3` retry a block or a value. All constructors return
  `t:expectation/0` values, not booleans.

  Ordinary ExUnit assertions, including custom messages and pattern matching,
  retain ExUnit semantics, and are steps of the test as with `use Playwright.Test` alone
  (`Playwright.Test.Assertions`), unless the module has `assert_steps: false`. With a typed
  expectation as the second argument,
  `assert/2` executes it and `refute/2` executes its negation. Both return the
  updated session. A third argument supplies expectation options.

  Negation retains the driver's retry and missing-element semantics. Refuting
  visibility accepts an absent or hidden element; use `count(locator, 0)` for
  absence. Static and Live drivers check structural visibility, while Playwright
  checks rendered visibility. Refutation does not turn driver errors into success.
  """
  @moduledoc groups: ["Running expectations", "Locator assertions", "Page assertions", "Polling and retrying", "Events"]

  import Fluffy.Internal.Step, only: [boxed: 2]
  import Fluffy.Options, only: [is_text: 1]

  alias Fluffy.Expect
  alias Fluffy.Expect.Internal
  alias Fluffy.Internal.Step
  alias Fluffy.Locator
  alias Fluffy.Options
  alias Fluffy.Session
  alias Playwright.Test.Assertions

  @dialyzer {:nowarn_function, run: 3}

  # `pass/2` and `poll/3` run the test's callbacks, as `unwrap/2` and `assert_event/3` do.
  @callback_kinds [:pass, :poll]

  @typedoc "An assertion built by a constructor. Run it with `assert/2` or `refute/2`."
  @type expectation :: %Expect{}
  @type text_expectation :: String.t() | Regex.t() | Playwright.RegExp.t()
  @type option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema()))
  @type count_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:count)))
  @type visible_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:visible)))
  @type disabled_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:disabled)))
  @type editable_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:editable)))
  @type enabled_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:enabled)))
  @type focused_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:focused)))
  @type in_viewport_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:in_viewport)))
  @type css_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:css)))
  @type js_property_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:js_property)))
  @type match_screenshot_option :: unquote(NimbleOptions.option_typespec(Options.action_schema(:screenshot)))
  @type role_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:role)))
  @type accessible_name_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:accessible_name)))
  @type accessible_description_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:accessible_description)))
  @type accessible_error_message_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:accessible_error_message)))
  @type match_aria_snapshot_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:aria_snapshot)))
  @type checked_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:checked)))
  @type value_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:value)))
  @type values_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:values)))
  @type text_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:text)))
  @type contain_text_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:contain_text)))
  @type attribute_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:attribute)))
  @type class_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:class)))
  @type contain_class_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:contain_class)))
  @type id_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:id)))
  @type attached_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:attached)))
  @type hidden_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:hidden)))
  @type empty_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:empty)))
  @type page_title_option ::
          unquote(NimbleOptions.option_typespec(Options.expectation_schema(:title)))
  @type page_url_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:url)))
  @type pass_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:pass)))
  @type poll_option :: unquote(NimbleOptions.option_typespec(Options.expectation_schema(:poll)))

  @type page_path_option :: unquote(NimbleOptions.option_typespec(Options.page_path_schema()))

  @doc group: "Running expectations"
  @doc "Imports the assertion vocabulary without conflicts with ExUnit or `Playwright.Test.Assertions`."
  defmacro __using__(_options) do
    # `use Playwright.Test` imports its step-recording assertions unless `assert_steps: false`;
    # keep them, but for the two names Fluffy's own take over. Otherwise ExUnit's.
    assertions =
      if Keyword.has_key?(__CALLER__.macros, Assertions),
        do: Assertions,
        else: ExUnit.Assertions

    quote do
      import Fluffy.Assert, except: [assert: 2, refute: 2]
      import Fluffy.Assert.Steps
      import unquote(assertions), except: [assert: 2, refute: 2]
    end
  end

  @doc group: "Running expectations"
  @doc """
  Executes a typed expectation, or delegates an ordinary assertion with a message to ExUnit.

  With `use Fluffy.Assert`, the imported `assert/2` is a macro that also records an assertion with
  a message as a step of the test, with its expression and line, as `use Playwright.Test` does.
  """
  @spec assert(Session.t(), expectation()) :: Session.t()
  @spec assert(term(), String.t() | keyword()) :: true
  def assert(session, %Expect{} = expectation), do: assert(session, expectation, [])
  def assert(expression, message), do: ExUnit.Assertions.assert(expression, message)

  @doc group: "Running expectations"
  @doc """
  Executes a negated expectation, or delegates an ordinary refutation with a message to ExUnit.

  With `use Fluffy.Assert`, it records a step as `assert/2` does.
  """
  @spec refute(Session.t(), expectation()) :: Session.t()
  @spec refute(term(), String.t() | keyword()) :: false
  def refute(session, %Expect{} = expectation), do: refute(session, expectation, [])
  def refute(expression, message), do: ExUnit.Assertions.refute(expression, message)

  @doc group: "Running expectations"
  @doc """
  Executes a typed expectation. Options here override options set on the expectation.

  #{NimbleOptions.docs(Options.expectation_schema())}
  """
  @spec assert(Session.t(), expectation(), [option()]) :: Session.t()
  # Not boxed: a box would locate an error in the callback at this call, not at its line.
  def assert(session, %Expect{kind: kind} = expectation, options) when kind in @callback_kinds,
    do: run(session, expectation, options)

  def assert(session, %Expect{} = expectation, options) do
    boxed Step.assertion_title("assert", Internal.describe(expectation)) do
      run(session, expectation, options)
    end
  end

  @doc group: "Running expectations"
  @doc """
  Executes a negated expectation, with the same options as `assert/3`.

  To refute a polled value, refute inside the assertion callback of `poll/3`.
  """
  @spec refute(Session.t(), expectation(), [option()]) :: Session.t()
  def refute(session, %Expect{kind: kind} = expectation, options) when kind in @callback_kinds,
    do: run(session, negate!(expectation), options)

  def refute(session, %Expect{} = expectation, options) do
    boxed Step.assertion_title("refute", Internal.describe(expectation)) do
      run(session, negate!(expectation), options)
    end
  end

  @doc group: "Running expectations"
  @doc """
  Asserts that at least one match is visible and returns the session.

  Use `assert(session, visible(locator))` to require a single unambiguous element.
  For DOM presence regardless of visibility, use a `count` expectation.
  """
  @spec assert_has(Session.t(), Locator.t(), [option()]) :: Session.t()
  def assert_has(session, %Locator{} = locator, options \\ []) do
    boxed Step.title("assert_has", [locator]) do
      run(session, negate!(count(Locator.filter(locator, visible: true), 0)), options)
    end
  end

  @doc group: "Running expectations"
  @doc """
  Asserts that none of the matches are visible and returns the session.

  Passes when nothing matches or all matches are hidden.
  Use `count(locator, 0)` to require DOM absence.
  """
  @spec refute_has(Session.t(), Locator.t(), [option()]) :: Session.t()
  def refute_has(session, %Locator{} = locator, options \\ []) do
    boxed Step.title("refute_has", [locator]) do
      run(session, count(Locator.filter(locator, visible: true), 0), options)
    end
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the number of elements matching the locator.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:count))}
  """
  @spec count(Locator.t(), non_neg_integer(), [count_option()]) :: expectation()
  def count(%Locator{} = locator, expected, options \\ []) when is_integer(expected) and expected >= 0 do
    native_expectation({:locator, locator}, :count, expected, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to be visible.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:visible))}
  """
  @spec visible(Locator.t(), [visible_option()]) :: expectation()
  def visible(%Locator{} = locator, options \\ []) do
    state_expectation(locator, :visible, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to be disabled.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:disabled))}
  """
  @spec disabled(Locator.t(), [disabled_option()]) :: expectation()
  def disabled(%Locator{} = locator, options \\ []) do
    native_expectation({:locator, locator}, :disabled, true, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to be editable.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:editable))}
  """
  @spec editable(Locator.t(), [editable_option()]) :: expectation()
  def editable(%Locator{} = locator, options \\ []) do
    state_expectation(locator, :editable, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to be enabled.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:enabled))}
  """
  @spec enabled(Locator.t(), [enabled_option()]) :: expectation()
  def enabled(%Locator{} = locator, options \\ []) do
    state_expectation(locator, :enabled, options)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts browser focus. Requires Playwright, including when negated.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:focused))}
  """
  @spec focused(Locator.t(), [focused_option()]) :: expectation()
  def focused(%Locator{} = locator, options \\ []) do
    native_expectation({:locator, locator}, :focused, true, options)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts that the target intersects the viewport. Requires Playwright, including when negated.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:in_viewport))}
  """
  @spec in_viewport(Locator.t(), [in_viewport_option()]) :: expectation()
  def in_viewport(%Locator{} = locator, options \\ []) do
    {timeout, matching} = Options.split_expectation!(:in_viewport, options)
    Internal.new({:locator, locator}, :in_viewport, matching, timeout)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts a computed CSS property of the target, equal to a string or matching a regular
  expression. Requires Playwright, including when negated.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:css))}
  """
  @spec css(Locator.t(), String.t(), text_expectation(), [css_option()]) :: expectation()
  def css(%Locator{} = locator, name, value, options \\ []) when is_binary(name) and is_text(value) do
    {timeout, matching} = Options.split_expectation!(:css, options)
    Internal.new({:locator, locator}, :css, {name, text_values!(:css, value), matching}, timeout)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts a JavaScript property of the target element, which can be a primitive or a
  plain serializable object. Requires Playwright, including when negated.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:js_property))}
  """
  @spec js_property(Locator.t(), String.t(), term(), [js_property_option()]) :: expectation()
  def js_property(%Locator{} = locator, name, value, options \\ []) when is_binary(name) do
    native_expectation({:locator, locator}, :js_property, {name, value}, options)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts that a screenshot of the target matches a baseline image, a `.png` or `.webp`
  file. Requires Playwright, including when negated.

      session |> assert(match_screenshot(by_role(:main), name: "main.png"))

  `Playwright.Test` resolves `name:` (or, without one, the test's name) to a file, as Playwright does; see "Snapshots" in its docs. A
  missing baseline is written there and fails the test at the end of its body, as in
  Playwright. A mismatch writes `-actual`, `-diff` and `-previous` images to the test's
  output dir. `path:` names the file itself instead, relative to the current working
  directory; elsewhere it is required. Commit the baselines.

  `config :playwright, :test` sets `update_snapshots:`, where `:none` fails on a
  missing baseline, `:missing` writes it and passes, and `:changed` or `:all` rewrite a
  mismatching one, and comparison defaults such as `expect: [to_have_screenshot: [max_diff_pixels: 10]]`.

  ## Options

  Playwright-only options pass through to #{Options.native_reference(:screenshot)}.

  #{NimbleOptions.docs(Options.action_schema(:screenshot))}
  """
  @spec match_screenshot(Locator.t(), [match_screenshot_option()]) :: expectation()
  def match_screenshot(%Locator{} = locator, options \\ []), do: screenshot_expectation({:locator, locator}, options)

  defp screenshot_expectation(target, options) do
    {timeout, native} = Options.split_action!(:screenshot, options)
    Internal.new(target, :screenshot, native, timeout)
  end

  @doc group: "Locator assertions"
  @doc """
  Asserts the target's ARIA role, such as `:button`. Static and LiveView compute it
  from markup, as for `Fluffy.Locator.by_role/2`.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:role))}
  """
  @spec role(Locator.t(), atom(), [role_option()]) :: expectation()
  def role(%Locator{} = locator, role, options \\ []) when is_atom(role) do
    native_expectation({:locator, locator}, :role, role, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Asserts the target's accessible name, equal to a string or matching a regular
  expression. Static and LiveView compute it from markup, as for `Fluffy.Locator.by_role/2`.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:accessible_name))}
  """
  @spec accessible_name(Locator.t(), text_expectation(), [accessible_name_option()]) :: expectation()
  def accessible_name(%Locator{} = locator, expected, options \\ []) when is_text(expected) do
    text_expectation(locator, :accessible_name, expected, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Asserts the target's accessible description, equal to a string or matching a regular
  expression. Static and LiveView compute it from markup, as for `Fluffy.Locator.by_role/2`.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:accessible_description))}
  """
  @spec accessible_description(Locator.t(), text_expectation(), [accessible_description_option()]) :: expectation()
  def accessible_description(%Locator{} = locator, expected, options \\ []) when is_text(expected) do
    text_expectation(locator, :accessible_description, expected, options)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts the target's accessible error message, equal to a string or matching a regular
  expression. Requires Playwright, including when negated.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:accessible_error_message))}
  """
  @spec accessible_error_message(Locator.t(), text_expectation(), [accessible_error_message_option()]) ::
          expectation()
  def accessible_error_message(%Locator{} = locator, expected, options \\ []) when is_text(expected) do
    text_expectation(locator, :accessible_error_message, expected, options)
  end

  @doc group: "Locator assertions"
  @doc playwright_only: true
  @doc """
  Asserts the target's ARIA snapshot against `expected`, the snapshot as YAML text, or
  against a snapshot file in its place. Requires Playwright, including when negated.

      session |> assert(match_aria_snapshot(by_css("body"), name: "body.aria.yml"))

  An empty `expected` fails with the current snapshot in its message, to paste in.

  The file is found as a screenshot baseline is (see `match_screenshot/2`): `name:`, or
  the test's name, resolved by `Playwright.Test`, or `path:`, relative to the current working directory. A missing file is written and fails
  the test at its end, or passes under `update_snapshots: :missing`; negated, it fails.
  Under `:none` a missing file fails, comparing against an empty snapshot. Negated, a
  missing file passes under `:none`, `:all` or `:changed`.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:aria_snapshot))}
  """
  @spec match_aria_snapshot(Locator.t(), String.t() | [match_aria_snapshot_option()], [
          match_aria_snapshot_option()
        ]) :: expectation()
  def match_aria_snapshot(%Locator{} = locator, expected_or_options, options \\ [])
      when is_binary(expected_or_options) or is_list(expected_or_options) do
    aria_snapshot_expectation({:locator, locator}, expected_or_options, options)
  end

  # The file travels with the expected value, for Playwright to raise if both are given.
  defp aria_snapshot_expectation(target, options, []) when is_list(options),
    do: aria_snapshot_expectation(target, nil, options)

  defp aria_snapshot_expectation(target, expected, options) when is_binary(expected) or is_nil(expected) do
    {timeout, file} = Options.split_expectation!(:aria_snapshot, options)
    Internal.new(target, :aria_snapshot, {expected, file}, timeout)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects a checkbox or radio to have Playwright's checked state.

  The default is checked. Pass `checked: false` for unchecked, or
  `indeterminate: true` for the browser-owned mixed state. The indeterminate
  state requires Playwright because it is a DOM property rather than HTML
  state available to the Static or LiveView drivers.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:checked))}
  """
  @spec checked(Locator.t(), [checked_option()]) :: expectation()
  def checked(%Locator{} = locator, options \\ []) do
    {timeout, state} = Options.split_expectation!(:checked, options)
    checked = Keyword.get(state, :checked, :unset)
    indeterminate = Keyword.get(state, :indeterminate, :unset)

    if indeterminate == true and checked != :unset do
      raise ArgumentError, "Fluffy.Assert.checked/2: :checked and indeterminate: true cannot be used together"
    end

    expected =
      cond do
        indeterminate == true -> :indeterminate
        checked == false -> :unchecked
        true -> :checked
      end

    Internal.new({:locator, locator}, :checked, expected, timeout)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target's input value to equal a string or match a regular
  expression (`~r/…/` or `Playwright.RegExp`). Matching uses the raw value.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:value))}
  """
  @spec value(Locator.t(), text_expectation(), [value_option()]) :: expectation()
  def value(%Locator{} = locator, expected, options \\ []) when is_text(expected) do
    native_expectation({:locator, locator}, :value, Internal.reg_exp(expected), options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the selected values of a multi-select. As in Playwright, it fails on
  any other element, a single select included; use `value/3` there.

  Each selected option, in document order, must match the corresponding
  expected string or regular expression. The list can mix strings and regexes
  and must have exactly as many entries as there are selected options.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:values))}
  """
  @spec values(Locator.t(), [text_expectation()], [values_option()]) :: expectation()
  def values(%Locator{} = locator, expected, options \\ []) when is_list(expected) do
    native_expectation({:locator, locator}, :values, text_values!(:values, expected), options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target's text to equal a string or match a regular expression.

  Text is the element's `textContent` without `<script>`, `<style>`, and
  `<noscript>` content, with a submit, button, or reset input contributing its
  value. A string compares normalized whitespace in both the text and the
  expected value, while a regular expression sees the text as is.

  A list asserts every element the locator matches, in order: there must be as
  many elements as expected values, and each must match its value. Any other
  form requires exactly one element.

  Negation still requires the element, except in the list form, where no
  elements are simply a list that does not match.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:text))}
  """
  @spec text(Locator.t(), text_expectation() | [text_expectation()], [text_option()]) :: expectation()
  def text(%Locator{} = locator, expected, options \\ []) when is_text(expected) or is_list(expected) do
    text_expectation(locator, :text, expected, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target's text to contain a string or match a regular expression.

  Reads and normalizes text like `text/3`. A list expects the values to
  match a subset of the elements the locator matches, in order; unlike
  `text/3`, the counts need not agree.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:contain_text))}
  """
  @spec contain_text(Locator.t(), text_expectation() | [text_expectation()], [contain_text_option()]) :: expectation()
  def contain_text(%Locator{} = locator, expected, options \\ []) when is_text(expected) or is_list(expected) do
    text_expectation(locator, :contain_text, expected, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to have the attribute, optionally with the given value.

  A `nil` value asserts that the attribute is present; options may take its
  place. A string compares the exact attribute value, without whitespace
  normalization.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:attribute))}
  """
  @spec attribute(Locator.t(), String.t()) :: expectation()
  @spec attribute(Locator.t(), String.t(), text_expectation() | nil | [attribute_option()]) :: expectation()
  @spec attribute(Locator.t(), String.t(), text_expectation() | nil, [attribute_option()]) :: expectation()
  def attribute(locator, name, value \\ nil, options \\ [])

  def attribute(%Locator{} = locator, name, options, []) when is_binary(name) and is_list(options),
    do: attribute(locator, name, nil, options)

  def attribute(%Locator{} = locator, name, value, options)
      when is_binary(name) and (is_nil(value) or is_text(value)) and is_list(options) do
    {timeout, matching} = Options.split_expectation!(:attribute, options)
    Internal.new({:locator, locator}, :attribute, {name, text_values!(:attribute, value), matching}, timeout)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target's `class` attribute to equal a string or match a regular
  expression. An element without one has an empty class.

  A list asserts every element the locator matches, in order, as in
  `text/3`. To match individual classes, use `contain_class/3`.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:class))}
  """
  @spec class(Locator.t(), text_expectation() | [text_expectation()], [class_option()]) :: expectation()
  def class(%Locator{} = locator, expected, options \\ []) when is_text(expected) or is_list(expected) do
    native_expectation({:locator, locator}, :class, text_values!(:class, expected), options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to have all the classes of a space-separated string, in any
  order.

  A list asserts every element the locator matches, in order, with one string
  for each element. Unlike `class/3`, this constructor takes no regular
  expression.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:contain_class))}
  """
  @spec contain_class(Locator.t(), String.t() | [String.t()], [contain_class_option()]) :: expectation()
  def contain_class(%Locator{} = locator, expected, options \\ []) when is_binary(expected) or is_list(expected) do
    if is_list(expected) and not Enum.all?(expected, &is_binary/1) do
      raise ArgumentError,
            "Fluffy.Assert.contain_class/3: expected a string of class names for each element, got: #{inspect(expected)}"
    end

    native_expectation({:locator, locator}, :contain_class, expected, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target's id to equal a string or match a regular expression. An
  element without one has an empty id.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:id))}
  """
  @spec id(Locator.t(), text_expectation(), [id_option()]) :: expectation()
  def id(%Locator{} = locator, expected, options \\ []) when is_text(expected) do
    native_expectation({:locator, locator}, :id, text_values!(:id, expected), options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to be attached to the document, visible or not.

  Pass `attached: false` to expect that nothing matches, like `refute/2`.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:attached))}
  """
  @spec attached(Locator.t(), [attached_option()]) :: expectation()
  def attached(%Locator{} = locator, options \\ []) do
    state_expectation(locator, :attached, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects the target to be hidden, which includes matching nothing.

  Negating it requires a visible element. Static and LiveView use the
  structural visibility of `visible/2`; see
  [Visibility and DOM presence](assertions.md#visibility-and-dom-presence).

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:hidden))}
  """
  @spec hidden(Locator.t(), [hidden_option()]) :: expectation()
  def hidden(%Locator{} = locator, options \\ []) do
    native_expectation({:locator, locator}, :hidden, true, options)
  end

  @doc group: "Locator assertions"
  @doc """
  Expects an input or textarea to have no value, or any other element to have no
  text besides whitespace.

  Negation still requires the element.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:empty))}
  """
  @spec empty(Locator.t(), [empty_option()]) :: expectation()
  def empty(%Locator{} = locator, options \\ []) do
    native_expectation({:locator, locator}, :empty, true, options)
  end

  # `visible: false` and the like assert the opposite state, as in Playwright.
  defp state_expectation(locator, kind, options) do
    {timeout, state} = Options.split_expectation!(kind, options)
    expectation = Internal.new({:locator, locator}, kind, true, timeout)
    if Keyword.get(state, kind, true), do: expectation, else: Internal.negate(expectation)
  end

  defp native_expectation(target, kind, expected, options),
    do: Internal.new(target, kind, expected, Options.validate_expectation!(kind, options))

  # The options that select how text is read and compared travel with the expected value.
  defp text_expectation(locator, kind, expected, options) do
    {timeout, matching} = Options.split_expectation!(kind, options)
    Internal.new({:locator, locator}, kind, {text_values!(kind, expected), matching}, timeout)
  end

  # Only matchers of arity 3 take a list.
  defp text_values!(matcher, expected) when is_list(expected) do
    if Enum.all?(expected, &is_text(&1)) do
      Enum.map(expected, &Internal.reg_exp/1)
    else
      raise ArgumentError,
            "Fluffy.Assert.#{matcher}: expected a list of strings or regular expressions, got: #{inspect(expected)}"
    end
  end

  defp text_values!(_matcher, expected), do: Internal.reg_exp(expected)

  @doc group: "Page assertions"
  @doc """
  Expects the active page title to equal a string or match a regular expression.

  Like Playwright's `toHaveTitle`, the assertion retries on Live and Playwright
  pages and normalizes whitespace before matching.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:title))}
  """
  @spec page_title(Fluffy.Page.title_expectation()) :: expectation()
  @spec page_title(Fluffy.Page.title_expectation(), [page_title_option()]) :: expectation()
  def page_title(expected, options \\ []) when is_text(expected) and is_list(options) do
    native_expectation(:page, :title, text_values!(:page_title, expected), options)
  end

  @doc group: "Page assertions"
  @doc """
  Expects the active page to have the requested URL, as Playwright's `toHaveURL`.

  A string is resolved against the session's base URL and must equal the complete URL,
  query and fragment included. A regular expression matches the URL, and a function gets the
  URL as a `%URI{}`, as Playwright passes a `URL`, and returns whether it matches. Keep
  predicates quick and nonblocking.

  See [Page assertions](assertions.md#page-assertions) for examples.

  ## Assertion options

  #{NimbleOptions.docs(Options.expectation_schema(:url))}
  """
  @spec page_url(Fluffy.Page.url_expectation()) :: expectation()
  @spec page_url(Fluffy.Page.url_expectation(), [page_url_option()]) :: expectation()
  def page_url(expected, options \\ [])

  def page_url(expected, options) when (is_text(expected) or is_function(expected, 1)) and is_list(options) do
    {timeout, matching} = Options.split_expectation!(:url, options)
    Internal.new(:page, :url, {Internal.reg_exp(expected), matching}, timeout)
  end

  @doc group: "Page assertions"
  @doc """
  Expects the active page's URI path to equal `expected`, ignoring the origin and fragment.

  Without `params:`, the query is ignored. A map matches a subset of the decoded query,
  regardless of order. Flat atom or string keys and scalar values (strings, atoms, and
  numbers) are converted with `to_string/1`. A unary predicate receives the decoded query
  as a map with string keys and values and returns whether it matches. An absent or empty
  query is `%{}`. Keep predicates quick and nonblocking.

  Decoding follows `URI.decode_query/1`, so the last value for a repeated key wins.
  For the full URL, raw query, or repeated pairs, use `page_url/2`.

      assert(session, page_path("/potions"))
      assert(session, page_path("/potions", params: %{state: "brewing", page: 2}))
      refute(session, page_path("/potions", params: &Map.has_key?(&1, "finished")))

  ## Options

  #{NimbleOptions.docs(Options.page_path_schema())}
  """
  @spec page_path(String.t(), [page_path_option()]) :: expectation()
  def page_path(expected, options \\ []) when is_binary(expected) and is_list(options) do
    {params, options} = options |> NimbleOptions.validate!(Options.page_path_schema()) |> Keyword.pop(:params)
    description = "active page to have path #{inspect(expected)}"
    description = if is_nil(params), do: description, else: "#{description} with params #{inspect(params)}"
    matches_params? = query_predicate(params)

    expectation =
      page_url(fn %URI{path: path, query: query} -> path == expected and matches_params?.(query) end, options)

    %{expectation | description: description}
  end

  @doc group: "Page assertions"
  @doc playwright_only: true
  @doc """
  Asserts that a screenshot of the active page matches a baseline image, like
  `match_screenshot/2`, which also says where baselines go.

  ## Options

  Playwright-only options pass through to #{Options.native_reference(:screenshot)}.

  #{NimbleOptions.docs(Options.action_schema(:screenshot))}
  """
  @spec page_match_screenshot([match_screenshot_option()]) :: expectation()
  def page_match_screenshot(options \\ []) when is_list(options), do: screenshot_expectation(:page, options)

  @doc group: "Page assertions"
  @doc playwright_only: true
  @doc """
  Asserts the active page's ARIA snapshot against `expected`, or a snapshot file in its
  place, like `match_aria_snapshot/3`, which also says how a missing file behaves.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:aria_snapshot))}
  """
  @spec page_match_aria_snapshot(String.t() | [match_aria_snapshot_option()], [
          match_aria_snapshot_option()
        ]) :: expectation()
  def page_match_aria_snapshot(expected_or_options, options \\ [])
      when (is_binary(expected_or_options) or is_list(expected_or_options)) and is_list(options) do
    aria_snapshot_expectation(:page, expected_or_options, options)
  end

  @doc group: "Page assertions"
  @doc "Expects the active page to have the given opener handle, or no opener with `nil`."
  @spec page_opener(Fluffy.Page.t() | nil, [option()]) :: expectation()
  def page_opener(expected, options \\ [])
      when (is_struct(expected, Fluffy.Page) or is_nil(expected)) and is_list(options) do
    Internal.new(:page, :opener, expected, options)
  end

  @doc group: "Polling and retrying"
  @doc """
  Retries a block until it stops raising, as Playwright's `expect(fn).toPass()`
  (`Playwright.Expect.to_pass!/2`), on every driver. `fun` gets the session.

  `assert/3` returns the session the passing attempt returned, or, if it returned something
  else, the session it was given. Each attempt runs to the end, so give the calls inside short
  timeouts; see [Polling and retrying blocks](assertions.md#polling-and-retrying-blocks).

  With `refute/2`, it retries until the block raises, as
  Playwright's `expect(fn).not.toPass()` (`Playwright.Expect.not_to_pass!/2`), and fails at the
  timeout if the block keeps passing.

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:pass))}
  """
  @spec pass((Session.t() -> term()), [pass_option()]) :: expectation()
  def pass(fun, options \\ []) when is_function(fun, 1) and is_list(options) do
    {timeout, native} = Options.split_expectation!(:pass, options)
    Internal.new(:page, :pass, {fun, native}, timeout)
  end

  @doc group: "Polling and retrying"
  @doc """
  Calls `fun` with the session again until `assertion` passes on the value it returns, as
  Playwright's `expect.poll` (`Playwright.Expect.poll!/3`), on every driver.

  A raising assertion retries; a raising `fun` fails immediately. The result is
  the input session. See [Polling and retrying blocks](assertions.md#polling-and-retrying-blocks).

  ## Options

  #{NimbleOptions.docs(Options.expectation_schema(:poll))}
  """
  @spec poll((Session.t() -> term()), (term() -> term()), [poll_option()]) :: expectation()
  def poll(fun, assertion, options \\ []) when is_function(fun, 1) and is_function(assertion, 1) and is_list(options) do
    {timeout, native} = Options.split_expectation!(:poll, options)
    Internal.new(:page, :poll, {fun, assertion, native}, timeout)
  end

  @doc group: "Events"
  @doc """
  Registers before the action, awaits a matching event, and optionally asserts on
  its value. Action and assertion callbacks run once in the caller; their return
  values are ignored. Returns the input session, retaining its page selection.
  """
  @spec assert_event(Session.t(), Fluffy.Event.t(), (Session.t() -> term())) :: Session.t()
  def assert_event(session, event, action), do: Fluffy.Event.expect(session, event, action, nil, [])

  @doc group: "Events"
  @doc "Asserts an event with an assertion callback or wait options."
  @spec assert_event(
          Session.t(),
          Fluffy.Event.t(),
          (Session.t() -> term()),
          (term() -> term()) | [Fluffy.Event.option()]
        ) :: Session.t()
  def assert_event(session, event, action, assertion) when is_function(assertion, 1),
    do: Fluffy.Event.expect(session, event, action, assertion, [])

  def assert_event(session, event, action, options) when is_list(options),
    do: Fluffy.Event.expect(session, event, action, nil, options)

  @doc group: "Events"
  @doc "Asserts an event with an assertion callback and wait options."
  @spec assert_event(Session.t(), Fluffy.Event.t(), (Session.t() -> term()), (term() -> term()), [
          Fluffy.Event.option()
        ]) :: Session.t()
  def assert_event(session, event, action, assertion, options) when is_function(assertion, 1) and is_list(options),
    do: Fluffy.Event.expect(session, event, action, assertion, options)

  defp run(%Session{} = session, %Expect{} = expectation, options) do
    expectation = Internal.merge_options(expectation, options)

    case expectation.target do
      {:locator, _locator} ->
        Fluffy.Backend.driver(session, :expect, [expectation])

      :page ->
        expect_active_page(session, expectation)
    end
  end

  defp negate!(%Expect{kind: :poll}) do
    raise ArgumentError,
          "Fluffy.Assert.refute/3: poll/3 can't be negated, as it polls until the assertion passes; " <>
            "refute in the assertion instead"
  end

  defp negate!(%Expect{} = expectation), do: Internal.negate(expectation)

  # Playwright's retry loop runs here, around Fluffy calls: no driver evaluates it.
  defp expect_active_page(%Session{} = session, %Expect{kind: :pass, expected: {fun, native}} = expectation) do
    call = if expectation.negated?, do: &Playwright.Expect.not_to_pass!/2, else: &Playwright.Expect.to_pass!/2

    case retry!(expectation, call, [fn -> fun.(session) end], native) do
      %Session{} = passed -> passed
      _value -> session
    end
  end

  defp expect_active_page(%Session{} = session, %Expect{kind: :poll, expected: {fun, assertion, native}} = expectation) do
    retry!(expectation, &Playwright.Expect.poll!/3, [fn -> fun.(session) end, assertion], native)
    session
  end

  defp expect_active_page(%Session{} = session, %Expect{kind: kind} = expectation)
       when kind in [:url, :title, :screenshot, :aria_snapshot] do
    Fluffy.Backend.driver(session, :expect, [expectation])
  end

  defp expect_active_page(%Session{} = session, %Expect{kind: :opener} = expectation) do
    actual = session |> Session.handle() |> Fluffy.Page.opener()
    Internal.assert!(expectation, actual == expectation.expected, actual)
    session
  end

  defp expect_active_page(_session, %Expect{} = expectation) do
    raise ArgumentError, "Fluffy.Assert.assert/3: unsupported active page expectation: #{Internal.describe(expectation)}"
  end

  # A Fluffy timeout as Playwright's (`Fluffy.Deadline.playwright/1`); without one, Playwright's
  # default. Its failure raises as every Fluffy expectation's does, with Playwright's message.
  # `:once` makes one attempt here: Playwright's loop checks its deadline before the first
  # attempt, so a 1ms timeout can make none.
  defp retry!(%Expect{} = expectation, call, arguments, native) do
    case Keyword.fetch(expectation.options, :timeout) do
      {:ok, :once} -> attempt!(expectation, arguments, native[:message])
      {:ok, timeout} -> apply(call, arguments ++ [Keyword.put(native, :timeout, Fluffy.Deadline.playwright(timeout))])
      :error -> apply(call, arguments ++ [native])
    end
  rescue
    error in Playwright.ExpectError -> failed!(expectation, Exception.message(error), __STACKTRACE__)
  end

  # As in `Playwright.Expect.poll!/3`, `fun` raising isn't the assertion failing.
  defp attempt!(%Expect{negated?: true} = expectation, [block], _message) do
    block.()
  catch
    _kind, _reason -> :ok
  else
    _value -> raise ExUnit.AssertionError, message: "Expected #{Internal.describe(expectation)}\nThe block passed"
  end

  defp attempt!(expectation, [block], message), do: checked!(expectation, block, message)

  defp attempt!(expectation, [fun, assertion], message) do
    value = fun.()
    checked!(expectation, fn -> assertion.(value) end, message)
  end

  # As Playwright's attempts: any kind fails one, and a `message:` comes first in the error.
  defp checked!(expectation, fun, message) do
    fun.()
  catch
    kind, reason ->
      error =
        if kind == :error,
          do: Exception.message(Exception.normalize(:error, reason, __STACKTRACE__)),
          else: Exception.format_banner(kind, reason)

      failed!(expectation, Enum.join(List.wrap(message) ++ [error], "\n\n"), __STACKTRACE__)
  end

  defp failed!(expectation, message, stacktrace) do
    reraise ExUnit.AssertionError, [message: "Expected #{Internal.describe(expectation)}\n" <> message], stacktrace
  end

  defp query_predicate(nil), do: fn _query -> true end

  defp query_predicate(params) when is_map(params) do
    pairs = Enum.map(params, fn {key, value} -> {to_string(key), to_string(value)} end)

    query_predicate(fn decoded ->
      Enum.all?(pairs, fn {key, value} -> Map.fetch(decoded, key) == {:ok, value} end)
    end)
  end

  defp query_predicate(predicate), do: fn query -> predicate.(URI.decode_query(query || "")) end
end
