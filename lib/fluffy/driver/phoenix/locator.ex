defmodule Fluffy.Driver.Phoenix.Locator do
  @moduledoc false

  alias Fluffy.Assertion.Internal
  alias Fluffy.Driver.Phoenix.HTML.Aria
  alias Fluffy.Driver.Phoenix.HTML.DocumentIndex
  alias Fluffy.Driver.Phoenix.HTML.Semantics
  alias Fluffy.Locator
  # StringUtils is internal to Playwright, which is pinned.
  alias Playwright.Isomorphic.LocatorUtils
  alias Playwright.Isomorphic.StringUtils

  # `checked_ids` returns the ids of the checked inputs and selected options, as the
  # controls' current state has them (`Fluffy.Driver.Phoenix.ClientDOM`); it is called
  # only for a role locator's `checked:` or `selected:`. Each match is its index node and its
  # element, so that nothing looks it up again.
  def resolve(document, %Locator{} = locator, checked_ids),
    do: resolve(Aria.for_document(document), {nil, document}, locator, control_state(locator, checked_ids))

  # For a document built for one query, which must not evict the real document's model.
  def resolve_uncached(document, %Locator{} = locator, checked_ids),
    do: resolve(Aria.new(document), {nil, document}, locator, control_state(locator, checked_ids))

  defp control_state(locator, checked_ids) do
    if Locator.Internal.role_option?(locator, [:checked, :selected]), do: checked_ids.(), else: MapSet.new()
  end

  # `root` is what the locator starts from, the document (which has no node) or a match;
  # `aria` models the whole page, which role, name and label computation looks across
  # regardless of it.
  defp resolve(aria, root, %Locator{} = locator, checked) do
    Enum.reduce(locator.operations, [root], fn
      {:and, right}, candidates ->
        matches = aria |> resolve(root, right, checked) |> MapSet.new(&id/1)
        Enum.filter(candidates, &MapSet.member?(matches, id(&1)))

      {:or, right}, candidates ->
        in_document_order(candidates ++ resolve(aria, root, right, checked))

      {:role, role, options}, candidates ->
        role_matches(candidates, aria, role, options, checked)

      {:label, text, options}, candidates ->
        label_matches(candidates, aria, text, options)

      {:text, text, options}, candidates ->
        text_matches(candidates, aria, text, Keyword.get(options, :exact, false))

      {:filter, options}, candidates ->
        filter_candidates(candidates, aria, options, checked)

      # `child` resolves separately inside each match of `parent`, `nth` included.
      {:within, parent, child}, candidates ->
        candidates
        |> Enum.flat_map(&resolve(aria, &1, parent, checked))
        |> Enum.flat_map(&resolve(aria, &1, child, checked))
        |> Enum.uniq_by(&id/1)

      operation, candidates ->
        apply_operation(operation, aria, candidates)
    end)
  end

  defp id({node, _element}), do: node.id

  # Ids are preorder.
  defp in_document_order(matches), do: matches |> Enum.uniq_by(&id/1) |> Enum.sort_by(&id/1)

  defp apply_operation({:css, selector}, aria, scopes) do
    query_scopes(scopes, aria, selector)
  end

  defp apply_operation({:attribute, attribute_name, text, options}, aria, scopes) do
    exact? = Keyword.get(options, :exact, false)

    scopes
    |> query_scopes(aria, "[#{attribute_name}]")
    |> Enum.filter(fn {_node, element} ->
      element
      |> element_attribute(attribute_name)
      |> attribute_matches?(text, exact?)
    end)
  end

  # Playwright's test id engine: any of the comma-separated names of the resolved
  # `test_id_attribute`, Playwright Test's (`Fluffy.Options.config!/1`), as the Playwright driver's.
  defp apply_operation({:test_id, test_id}, aria, scopes) do
    names = test_id_attribute_names()

    scopes
    |> query_scopes(aria, Enum.map_join(names, ",", &"[#{escape_identifier(&1)}]"))
    |> Enum.filter(fn {_node, element} ->
      Enum.any?(names, &attribute_matches?(element_attribute(element, &1), test_id, true))
    end)
  end

  defp apply_operation({:nth, index}, _aria, scopes) do
    case Enum.at(scopes, index) do
      nil -> []
      match -> [match]
    end
  end

  defp filter_candidates(candidates, aria, options, checked) do
    options =
      Enum.map(options, fn
        {key, text} when key in [:has_text, :has_not_text] -> {key, expected_text(text, false)}
        option -> option
      end)

    Enum.filter(candidates, fn {node, _element} = candidate ->
      Enum.all?(options, fn
        {:has_text, text} -> contains_text?(Semantics.text(node), text)
        {:has_not_text, text} -> not contains_text?(Semantics.text(node), text)
        {:visible, visible?} -> Aria.visible?(aria, node) == visible?
        {:has, %Locator{} = child} -> resolve(aria, candidate, child, checked) != []
        {:has_not, %Locator{} = child} -> resolve(aria, candidate, child, checked) == []
      end)
    end)
  end

  # Playwright's role engine (roleSelectorEngine.ts queryRole). `checked` holds the ids
  # of checked inputs and selected options.
  defp role_matches(scopes, aria, role, options, checked) do
    validate_role_options!(role, options)
    role = role |> to_string() |> String.downcase()
    include_hidden? = Keyword.get(options, :include_hidden, false)
    exact? = Keyword.get(options, :exact, false)
    expected_name = options |> Keyword.get(:name) |> expected_text(exact?)
    expected_description = options |> Keyword.get(:description) |> expected_text(exact?)

    scopes
    |> scoped_nodes(aria)
    |> Enum.filter(fn {node, _element} ->
      Aria.role(aria, node) == role and Enum.all?(options, &state_matches?(aria, node, &1, checked)) and
        (include_hidden? or not Aria.hidden?(aria, node)) and
        accessible_text_matches?(fn -> Aria.name(aria, node, include_hidden?) end, expected_name, exact?) and
        accessible_text_matches?(fn -> Aria.description(aria, node, include_hidden?) end, expected_description, exact?)
    end)
  end

  # Playwright's role engine rejects a state option for a role without that state, as it
  # resolves the locator.
  defp validate_role_options!(role, options) do
    name = role |> to_string() |> String.downcase()

    Enum.each(options, fn {key, _value} ->
      roles = Aria.option_roles(key)

      if roles && name not in roles do
        locator = Locator.Internal.describe(Locator.Internal.new({:role, role, options}))
        supported = roles |> Enum.sort() |> Enum.map_join(", ", &inspect/1)

        raise ArgumentError,
              "#{locator}: #{inspect(Atom.to_string(key))} attribute is only supported for roles: #{supported}"
      end
    end)
  end

  defp state_matches?(aria, node, {:checked, expected}, checked),
    do: Aria.aria_checked(aria, node, MapSet.member?(checked, node.id)) == expected

  defp state_matches?(aria, node, {:selected, expected}, checked),
    do: Aria.selected(aria, node, MapSet.member?(checked, node.id)) == expected

  defp state_matches?(aria, node, {:pressed, expected}, _checked), do: Aria.pressed(aria, node) == expected
  defp state_matches?(aria, node, {:expanded, expected}, _checked), do: Aria.expanded(aria, node) == expected
  defp state_matches?(aria, node, {:level, expected}, _checked), do: Aria.level(aria, node) == expected
  defp state_matches?(aria, node, {:disabled, expected}, _checked), do: Aria.aria_disabled?(aria, node) == expected
  defp state_matches?(_aria, _node, _option, _checked), do: true

  # Playwright's text engine also matches the scope itself.
  defp text_matches(scopes, aria, text, exact?) do
    scopes
    |> Enum.flat_map(&self_and_scoped_nodes(aria, &1))
    |> in_document_order()
    |> matching_text_elements(expected_text(text, exact?), exact?)
  end

  # Only a matching direct child suppresses the parent. An anchored regex can
  # match a grandchild without matching the child around it.
  defp matching_text_elements(nodes, %Regex{} = text, _exact?) do
    Enum.filter(nodes, fn {node, _element} -> regex_text_matches?(node, text) end)
  end

  # With strings, keep the deepest matches. Ids are preorder, so a match's
  # descendants are the matches up to its last_id.
  defp matching_text_elements(nodes, text, exact?) do
    nodes
    |> Enum.filter(fn {node, _element} -> node_text_matches?(node, text, exact?) end)
    |> Enum.chunk_every(2, 1)
    |> Enum.flat_map(fn
      [{%{last_id: last_id}, _element}, {%{id: next_id}, _next}] when next_id <= last_id -> []
      [match | _next] -> [match]
    end)
  end

  defp regex_text_matches?(%{selector_path: [{"html", _}, {"head", _} | _]}, _expected), do: false

  # Playwright excludes document.head from text matching. It contributes empty
  # text to the root and can suppress the root if the regex matches empty text.
  defp regex_text_matches?(%{selector_path: [{"html", _}], children: children} = node, expected) do
    children =
      Enum.map(children, fn
        {"head", attributes, _children} -> {"head", attributes, []}
        child -> child
      end)

    own_text_matches?(%{node | children: children}, expected)
  end

  defp regex_text_matches?(node, expected), do: own_text_matches?(node, expected)

  defp own_text_matches?(%{children: children} = node, expected),
    do: node_text_matches?(node, expected, false) and not Enum.any?(children, &child_text_matches?(&1, expected))

  defp child_text_matches?({tag, attributes, children}, expected),
    do: text_matches?(Semantics.text(%{tag: tag, attributes: attributes, children: children}), expected, false)

  defp child_text_matches?(_text_or_comment, _expected), do: false

  defp self_and_scoped_nodes(aria, {nil, _document} = root), do: Aria.scoped_nodes(aria, root)
  defp self_and_scoped_nodes(aria, scope), do: [scope | Aria.scoped_nodes(aria, scope)]

  # Playwright's label engine: the elements in scope with a matching label, by
  # getElementLabels. A label or reference may be anywhere in the document.
  defp label_matches(scopes, aria, text, options) do
    exact? = Keyword.get(options, :exact, false)
    text = expected_text(text, exact?)

    scopes
    |> scoped_nodes(aria)
    |> Enum.filter(fn {node, _element} ->
      aria |> Aria.element_labels(node) |> Enum.any?(&text_matches?(&1, text, exact?))
    end)
  end

  @doc false
  def scoped_nodes(scopes, aria) do
    scopes
    |> Enum.flat_map(&Aria.scoped_nodes(aria, &1))
    |> in_document_order()
  end

  # The accessible name or description, computed only when expected.
  defp accessible_text_matches?(_text, nil, _exact?), do: true

  # As upstream, a regular expression sees the normalized text.
  defp accessible_text_matches?(text, %Regex{} = expected, _exact?),
    do: Regex.match?(expected, StringUtils.normalize_white_space(text.()))

  defp accessible_text_matches?(text, expected, exact?), do: text_matches?(text.(), expected, exact?)

  # As in Playwright's chains, a query finds a scope's descendants only, except that its
  # text engine also matches the scope itself.
  defp query_scopes(scopes, aria, selector) do
    scopes
    |> Enum.flat_map(fn {scope_node, scope} ->
      matches = DocumentIndex.with_entries(aria.index, LazyHTML.query(scope, selector))
      if scope_node, do: Enum.reject(matches, &(id(&1) == scope_node.id)), else: matches
    end)
    |> Enum.uniq_by(&id/1)
  end

  defp node_text_matches?(%{tag: tag}, _expected, _exact?) when tag in ~w(script style noscript), do: false
  defp node_text_matches?(node, expected, exact?), do: text_matches?(Semantics.text(node), expected, exact?)

  defp test_id_attribute_names,
    do: :test_id_attribute |> Fluffy.Options.config!() |> LocatorUtils.split_test_id_attribute_names()

  # The names are CSS identifiers (`Fluffy.Options.test_id_attribute/1`), but LazyHTML rejects
  # non-ASCII characters in a selector's identifier unless they are escaped.
  defp escape_identifier(name) do
    for <<char::utf8 <- name>>, into: "" do
      if char < 0x80, do: <<char::utf8>>, else: "\\#{Integer.to_string(char, 16)} "
    end
  end

  defp element_attribute(element, name) do
    case LazyHTML.attribute(element, name) do
      [value] -> value
      [] -> nil
    end
  end

  # `filter/2`'s `has_text:` is a case-insensitive substring or a regex, as in Playwright.
  defp contains_text?(actual, expected), do: text_matches?(actual, expected, false)

  # What `text_matches?/3` expects, prepared once per process like `Internal.compile/1`'s
  # regular expressions, as a nested locator resolves again in each candidate.
  @doc false
  def expected_text(text, exact?) when is_binary(text) do
    key = {__MODULE__, :expected_text, text, exact?}

    with nil <- Process.get(key) do
      expected = StringUtils.normalize_white_space(text)
      expected = if exact?, do: expected, else: String.downcase(expected)
      Process.put(key, expected)
      expected
    end
  end

  def expected_text(text, _exact?), do: Internal.compile(text)

  # `expected` comes from `expected_text/2`, with the same `exact?`.
  @doc false
  def text_matches?(nil, _expected, _exact?), do: false

  # As upstream, a regular expression ignores `exact?` and sees the text as is.
  def text_matches?(actual, %Regex{} = expected, _exact?), do: Regex.match?(expected, actual)

  def text_matches?(actual, expected, true), do: StringUtils.normalize_white_space(actual) == expected

  def text_matches?(actual, expected, false) do
    actual
    |> StringUtils.normalize_white_space()
    |> String.downcase()
    |> String.contains?(expected)
  end

  defp attribute_matches?(nil, _expected, _exact?), do: false

  defp attribute_matches?(actual, expected, exact?) when exact? or is_struct(expected, Playwright.RegExp),
    do: Internal.matches?(expected, actual)

  defp attribute_matches?(actual, expected, false) do
    String.contains?(String.downcase(actual), String.downcase(expected))
  end
end
