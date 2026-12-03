defmodule Fluffy.Driver.Phoenix.ClientDOM.Expectation do
  @moduledoc false

  alias Fluffy.Assertion
  alias Fluffy.Driver.Phoenix.ClientDOM
  alias Fluffy.Driver.Phoenix.HTML.Aria
  alias Fluffy.Driver.Phoenix.HTML.DocumentIndex
  alias Fluffy.Driver.Phoenix.HTML.Semantics
  # StringUtils is internal to Playwright, which is pinned.
  alias Playwright.Isomorphic.StringUtils

  # Evaluate one DOM snapshot. Drivers own retries, negation, and diagnostics.
  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: :count, expected: expected}) do
    actual = client_dom |> ClientDOM.resolve(locator) |> length()
    {actual == expected, actual}
  end

  def evaluate(client_dom, %Assertion{target: :page, kind: :title, expected: expected}) do
    actual = ClientDOM.title(client_dom)
    {Assertion.Internal.title_matches?(expected, actual), actual}
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: kind}) when kind in [:visible, :hidden] do
    case strict_candidates!(client_dom, locator) do
      [] ->
        {kind == :hidden, missing(client_dom, locator)}

      [{node, element}] ->
        visible? = Aria.visible?(Aria.for_document(client_dom.document), node)
        state = if visible?, do: "visible", else: "hidden"

        {visible? == (kind == :visible),
         {:diagnostic, fn -> "Matched a #{state} element: #{Fluffy.Expectation.snippet(element)}" end}}
    end
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: :attached}) do
    case strict_candidates!(client_dom, locator) do
      [] -> {false, missing(client_dom, locator)}
      [{_node, element}] -> {true, {:diagnostic, fn -> "Matched an element: #{Fluffy.Expectation.snippet(element)}" end}}
    end
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: :empty} = expectation) do
    with_element(client_dom, locator, expectation, fn
      %{tag: tag} = target when tag in ["input", "textarea"] ->
        actual = ClientDOM.target_value(client_dom, target)
        {actual == "", actual}

      target ->
        actual = Semantics.text_content(target)
        {String.trim(actual) == "", actual}
    end)
  end

  def evaluate(
        client_dom,
        %Assertion{target: {:locator, locator}, kind: :text, expected: {expected, options}} = expectation
      ) do
    match = &text_matches?(&1, &2, normalize: true, ignore_case: options[:ignore_case])
    evaluate_text(client_dom, locator, expectation, compile(expected, options[:ignore_case]), match, true)
  end

  def evaluate(
        client_dom,
        %Assertion{target: {:locator, locator}, kind: :contain_text, expected: {expected, options}} = expectation
      ) do
    match = &text_matches?(&1, &2, normalize: true, ignore_case: options[:ignore_case], contains: true)
    evaluate_text(client_dom, locator, expectation, compile(expected, options[:ignore_case]), match, false)
  end

  def evaluate(
        client_dom,
        %Assertion{target: {:locator, locator}, kind: :attribute, expected: {name, value, options}} = expectation
      ) do
    with_element(client_dom, locator, expectation, fn target ->
      actual = Semantics.attribute(target.attributes, name)

      cond do
        is_nil(value) -> {not is_nil(actual), actual}
        is_nil(actual) -> {false, actual}
        true -> {text_matches?(value, actual, ignore_case: options[:ignore_case]), actual}
      end
    end)
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: :class, expected: expected} = expectation) do
    evaluate_class(client_dom, locator, expectation, compile(expected, nil), &text_matches?(&1, &2, []))
  end

  def evaluate(
        client_dom,
        %Assertion{target: {:locator, locator}, kind: :contain_class, expected: expected} = expectation
      ) do
    evaluate_class(client_dom, locator, expectation, expected, &contains_classes?/2)
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: :id, expected: expected} = expectation) do
    with_element(client_dom, locator, expectation, fn target ->
      actual = Semantics.attribute(target.attributes, "id") || ""
      {text_matches?(expected, actual, []), actual}
    end)
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: :role, expected: expected} = expectation) do
    with_node(client_dom, locator, expectation, fn aria, node ->
      actual = Aria.role(aria, node) || ""
      {actual == to_string(expected), actual}
    end)
  end

  def evaluate(
        client_dom,
        %Assertion{target: {:locator, locator}, kind: kind, expected: {expected, options}} = expectation
      )
      when kind in [:accessible_name, :accessible_description] do
    with_node(client_dom, locator, expectation, fn aria, node ->
      actual = if kind == :accessible_name, do: Aria.name(aria, node), else: Aria.description(aria, node)
      {text_matches?(expected, actual, normalize: true, ignore_case: options[:ignore_case]), actual}
    end)
  end

  def evaluate(client_dom, %Assertion{target: {:locator, locator}, kind: kind} = expectation)
      when kind in [:enabled, :disabled, :editable, :checked, :value, :values] do
    with_element(client_dom, locator, expectation, fn target ->
      control = ClientDOM.follow_label(client_dom, target)
      evaluate_control(client_dom, control, locator, kind, expectation.expected)
    end)
  end

  defp evaluate_control(client_dom, control, _locator, kind, _expected) when kind in [:enabled, :disabled] do
    actual = ClientDOM.target_disabled?(client_dom, control) == (kind == :disabled)
    {actual, actual}
  end

  defp evaluate_control(client_dom, control, locator, :editable, _expected) do
    actual = ClientDOM.editable?(client_dom, control, locator)
    {actual, actual}
  end

  defp evaluate_control(client_dom, control, locator, :checked, expected) do
    actual = ClientDOM.checked?(client_dom, control, locator)
    {actual == (expected == :checked), actual}
  end

  defp evaluate_control(client_dom, control, locator, :value, expected) do
    actual = ClientDOM.input_value(client_dom, control, locator, :not_input_element)
    {Assertion.Internal.matches?(expected, actual), actual}
  end

  defp evaluate_control(client_dom, control, locator, :values, expected) do
    actual = ClientDOM.selected_values(client_dom, control, locator)
    {matches_in_order?(expected, actual, &Assertion.Internal.matches?/2, true), actual}
  end

  defp evaluate_text(client_dom, locator, _expectation, expected, match, exact_length?) when is_list(expected) do
    actual = client_dom |> ClientDOM.targets(locator) |> Enum.map(&Semantics.text/1)
    {matches_in_order?(expected, actual, match, exact_length?), actual}
  end

  defp evaluate_text(client_dom, locator, expectation, expected, match, _exact_length?) do
    with_element(client_dom, locator, expectation, fn target ->
      actual = Semantics.text(target)
      {match.(expected, actual), actual}
    end)
  end

  defp evaluate_class(client_dom, locator, _expectation, expected, match) when is_list(expected) do
    actual = client_dom |> ClientDOM.targets(locator) |> Enum.map(&class_attribute/1)
    {matches_in_order?(expected, actual, match, true), actual}
  end

  defp evaluate_class(client_dom, locator, expectation, expected, match) do
    with_element(client_dom, locator, expectation, fn target ->
      actual = class_attribute(target)
      {match.(expected, actual), actual}
    end)
  end

  # Without an element, neither the assertion nor its negation can pass.
  defp with_element(client_dom, locator, %Assertion{negated?: negated?}, fun) do
    case ClientDOM.targets(client_dom, locator) do
      [] -> {negated?, missing(client_dom, locator)}
      [target] -> fun.(target)
      targets -> strictness_error!(locator, Enum.map(targets, & &1.element))
    end
  end

  defp with_node(client_dom, locator, expectation, fun) do
    with_element(client_dom, locator, expectation, fn target ->
      aria = Aria.for_document(client_dom.document)
      {:ok, node} = DocumentIndex.fetch_by_id(aria.index, target.id)
      fun.(aria, node)
    end)
  end

  # The Live driver only formats the terminal attempt. Use that same snapshot
  # for the scoped name lookup and the page text.
  defp missing(client_dom, locator),
    do: {:diagnostic, fn -> ClientDOM.Diagnostics.missing_assertion(client_dom, locator) end}

  defp strict_candidates!(client_dom, locator) do
    matches = ClientDOM.resolve_with_nodes(client_dom, locator)
    if length(matches) > 1, do: strictness_error!(locator, Enum.map(matches, &elem(&1, 1)))
    matches
  end

  defp strictness_error!(locator, candidates) do
    raise ExUnit.AssertionError, message: Fluffy.Expectation.strictness_message(locator, candidates)
  end

  # Each expected value must match a later element than the one before it. An
  # exact length makes that a pairwise comparison.
  defp matches_in_order?(expected, actual, match, exact_length?) do
    (not exact_length? or length(expected) == length(actual)) and matches_sequentially?(expected, actual, match)
  end

  defp matches_sequentially?([], _actual, _match), do: true
  defp matches_sequentially?(_expected, [], _match), do: false

  defp matches_sequentially?([expected | rest] = values, [actual | remaining], match) do
    if match.(expected, actual) do
      matches_sequentially?(rest, remaining, match)
    else
      matches_sequentially?(values, remaining, match)
    end
  end

  # `ignore_case:` overrides a regular expression's `i` flag.
  defp compile(expected, ignore_case) when is_list(expected), do: Enum.map(expected, &compile(&1, ignore_case))

  defp compile(%Playwright.RegExp{} = expected, ignore_case),
    do: expected |> Assertion.Internal.ignore_case(ignore_case) |> Assertion.Internal.compile()

  defp compile(expected, _ignore_case), do: expected

  defp text_matches?(%Regex{} = expected, actual, _options), do: is_binary(actual) and Regex.match?(expected, actual)

  defp text_matches?(%Playwright.RegExp{} = expected, actual, options) do
    expected |> Assertion.Internal.ignore_case(options[:ignore_case]) |> Assertion.Internal.matches?(actual)
  end

  defp text_matches?(expected, actual, options) when is_binary(expected) do
    expected = comparable(expected, options)
    actual = comparable(actual, options)
    if options[:contains], do: String.contains?(actual, expected), else: actual == expected
  end

  defp comparable(text, options) do
    text = if options[:normalize], do: StringUtils.normalize_white_space(text), else: text
    if options[:ignore_case], do: String.downcase(text), else: text
  end

  defp contains_classes?(expected, actual) do
    classes = String.split(actual)
    expected |> String.split() |> Enum.all?(&(&1 in classes))
  end

  defp class_attribute(target), do: Semantics.attribute(target.attributes, "class") || ""
end
