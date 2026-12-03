defmodule Fluffy.Assertion.Internal do
  @moduledoc false
  # Builds, matches and describes `Fluffy.Assertion` values for the assertion API and drivers.

  alias Fluffy.Assertion
  alias Fluffy.Locator
  alias Fluffy.Options
  # StringUtils is internal to Playwright, which is pinned.
  alias Playwright.Isomorphic.StringUtils
  alias Playwright.Isomorphic.UrlMatch
  alias Playwright.RegExp

  @doc """
  An expected text value as every driver matches it: an Elixir `Regex` becomes the
  `Playwright.RegExp` that Playwright runs, raising `ArgumentError` on PCRE-only syntax.
  """
  def reg_exp(%Regex{} = expected), do: RegExp.new(expected)
  def reg_exp(expected), do: expected

  @doc "Whether `actual` equals `expected` or matches its regular expression, with JS semantics."
  def matches?(%RegExp{} = expected, actual) when is_binary(actual), do: expected |> compile() |> Regex.match?(actual)

  def matches?(expected, actual), do: actual == expected

  @doc """
  A `Playwright.RegExp` compiled once per process, as locators and expectations retry
  and match each element; any other value as it is.
  """
  def compile(%RegExp{} = expected) do
    key = {__MODULE__, :reg_exp, expected}

    with nil <- Process.get(key) do
      regex = RegExp.compile!(expected)
      Process.put(key, regex)
      regex
    end
  end

  def compile(expected), do: expected

  @doc """
  Whether `url` matches a `Fluffy.Assert.page_url/2` expectation on the Phoenix drivers, as in
  Playwright's `toHaveURL`: a string resolved against `base_url` equals the URL, a
  regular expression matches it, and a predicate gets it as a `%URI{}`. `ignore_case:` compares
  strings and predicate URLs in lower case and overrides a regular expression's `i` flag.
  """
  def url_matches?({expected, options}, base_url, url) when is_binary(url) do
    ignore_case = options[:ignore_case]

    cond do
      is_binary(expected) ->
        expected = UrlMatch.construct_url_based_on_base_url(base_url, expected)
        if ignore_case, do: String.downcase(expected) == String.downcase(url), else: expected == url

      is_struct(expected, RegExp) ->
        matches?(ignore_case(expected, ignore_case), url)

      true ->
        url = if ignore_case, do: String.downcase(url), else: url
        !!UrlMatch.url_matches(nil, base_url, url, expected)
    end
  end

  def url_matches?(_expected, _base_url, _url), do: false

  @doc """
  Applies `ignore_case:` to a regular expression. It takes precedence over the expression's
  own `i` flag, as in Playwright.
  """
  def ignore_case(%RegExp{} = expected, nil), do: expected

  def ignore_case(%RegExp{flags: flags} = expected, ignore_case),
    do: RegExp.new(expected, String.replace(flags, "i", "") <> if(ignore_case, do: "i", else: ""))

  @doc "Whether a page title matches `expected`, comparing normalized whitespace."
  def title_matches?(expected, actual) when is_binary(actual) do
    actual = StringUtils.normalize_white_space(actual)

    case expected do
      %RegExp{} -> matches?(expected, actual)
      expected when is_binary(expected) -> StringUtils.normalize_white_space(expected) == actual
    end
  end

  def title_matches?(_expected, _actual), do: false

  @doc "An expectation with validated shared options."
  def new(target, kind, expected, options \\ []) when is_atom(kind) and is_list(options) do
    %Assertion{
      target: target,
      kind: kind,
      expected: expected,
      options: validate_options!(options)
    }
  end

  @doc "Negates `expectation`."
  def negate(%Assertion{} = expectation) do
    %{expectation | negated?: not expectation.negated?}
  end

  @doc "Merges validated shared options into `expectation`."
  def merge_options(%Assertion{} = expectation, options) when is_list(options) do
    %{expectation | options: Keyword.merge(expectation.options, validate_options!(options))}
  end

  @doc "Describes `expectation` for failure messages."
  def describe(%Assertion{} = expectation) do
    expectation
    |> positive_description()
    |> maybe_negated(expectation.negated?)
  end

  @doc "Raises the failure of `expectation` unless `passed?`, negated as `expectation` is."
  def assert!(%Assertion{} = expectation, passed?, actual) do
    if passed? == expectation.negated? do
      raise ExUnit.AssertionError, message: failure_message(expectation, actual)
    end

    :ok
  end

  @doc "The failure message of `expectation` when it got `actual`."
  def failure_message(%Assertion{} = expectation, {:diagnostic, format}),
    do: "Expected #{describe(expectation)}\n#{format.()}"

  def failure_message(%Assertion{} = expectation, actual), do: "Expected #{describe(expectation)}, got #{inspect(actual)}"

  defp validate_options!(options), do: Options.validate_expectation!(options)

  defp positive_description(%Assertion{description: description}) when is_binary(description), do: description

  defp positive_description(%Assertion{target: {:locator, locator}, kind: kind, expected: expected}) do
    "#{Locator.Internal.describe(locator)} #{locator_matcher_description(kind, expected)}"
  end

  defp positive_description(%Assertion{target: :page, kind: :url, expected: {expected, options}}) do
    "active page to have URL #{inspect(expected)}#{ignoring_case(options)}"
  end

  defp positive_description(%Assertion{target: :page, kind: :title, expected: expected}) do
    "active page to have title #{inspect(expected)}"
  end

  defp positive_description(%Assertion{target: :page, kind: :opener, expected: expected}) do
    "active page to have opener #{inspect(expected)}"
  end

  defp positive_description(%Assertion{kind: :pass}), do: "the block to pass"

  defp positive_description(%Assertion{kind: :poll}), do: "the polled value to pass the assertion"

  defp positive_description(%Assertion{target: :page, kind: :screenshot, expected: options}) do
    "active page to match the screenshot#{snapshot_file(options)}"
  end

  defp positive_description(%Assertion{target: :page, kind: :aria_snapshot, expected: expected}) do
    "active page #{locator_matcher_description(:aria_snapshot, expected)}"
  end

  defp locator_matcher_description(:checked, :checked), do: "to be checked"
  defp locator_matcher_description(:checked, :unchecked), do: "to be unchecked"
  defp locator_matcher_description(:checked, :indeterminate), do: "to be indeterminate"
  defp locator_matcher_description(:count, expected), do: "to have count #{inspect(expected)}"
  defp locator_matcher_description(:disabled, _expected), do: "to be disabled"
  defp locator_matcher_description(:editable, _expected), do: "to be editable"
  defp locator_matcher_description(:enabled, _expected), do: "to be enabled"
  defp locator_matcher_description(:focused, _expected), do: "to be focused"
  defp locator_matcher_description(:in_viewport, []), do: "to be in viewport"
  defp locator_matcher_description(:in_viewport, ratio: ratio), do: "to be in viewport with ratio #{ratio}"
  defp locator_matcher_description(:css, {name, value, _options}), do: "to have CSS #{name} #{inspect(value)}"
  defp locator_matcher_description(:js_property, {name, value}), do: "to have JS property #{name} #{inspect(value)}"

  defp locator_matcher_description(:screenshot, options), do: "to match the screenshot#{snapshot_file(options)}"

  defp locator_matcher_description(:aria_snapshot, {nil, options}),
    do: "to match the ARIA snapshot#{snapshot_file(options)}"

  defp locator_matcher_description(:aria_snapshot, {expected, _options}),
    do: "to match the ARIA snapshot #{inspect(expected)}"

  defp locator_matcher_description(:role, expected), do: "to have role #{inspect(expected)}"

  defp locator_matcher_description(:accessible_name, {expected, options}),
    do: "to have accessible name #{inspect(expected)}#{ignoring_case(options)}"

  defp locator_matcher_description(:accessible_description, {expected, options}),
    do: "to have accessible description #{inspect(expected)}#{ignoring_case(options)}"

  defp locator_matcher_description(:accessible_error_message, {expected, options}),
    do: "to have accessible error message #{inspect(expected)}#{ignoring_case(options)}"

  defp locator_matcher_description(:value, expected), do: "to have value #{inspect(expected)}"
  defp locator_matcher_description(:values, expected), do: "to have values #{inspect(expected)}"
  defp locator_matcher_description(:visible, _expected), do: "to be visible"
  defp locator_matcher_description(:attached, _expected), do: "to be attached"
  defp locator_matcher_description(:hidden, _expected), do: "to be hidden"
  defp locator_matcher_description(:empty, _expected), do: "to be empty"
  defp locator_matcher_description(:class, expected), do: "to have class #{inspect(expected)}"
  defp locator_matcher_description(:contain_class, expected), do: "to contain class #{inspect(expected)}"
  defp locator_matcher_description(:id, expected), do: "to have id #{inspect(expected)}"

  defp locator_matcher_description(:text, {expected, options}),
    do: "to have text #{inspect(expected)}#{ignoring_case(options)}"

  defp locator_matcher_description(:contain_text, {expected, options}),
    do: "to contain text #{inspect(expected)}#{ignoring_case(options)}"

  defp locator_matcher_description(:attribute, {name, nil, _options}), do: "to have attribute #{inspect(name)}"

  defp locator_matcher_description(:attribute, {name, value, options}),
    do: "to have attribute #{inspect(name)} with value #{inspect(value)}#{ignoring_case(options)}"

  # A file derived from the test's name is not known here.
  defp snapshot_file(options) do
    cond do
      options[:path] -> " at #{inspect(options[:path])}"
      options[:name] -> " named #{inspect(options[:name])}"
      true -> ""
    end
  end

  defp ignoring_case(options), do: if(options[:ignore_case], do: ", ignoring case", else: "")

  defp maybe_negated(description, false), do: description
  defp maybe_negated(description, true), do: "not " <> description
end
