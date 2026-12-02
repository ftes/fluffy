defmodule Fluffy.Driver.Phoenix.ClientDOM.Query do
  @moduledoc false

  alias Fluffy.Driver.Phoenix.HTML.Aria
  alias Fluffy.Driver.Phoenix.HTML.DocumentIndex
  alias Fluffy.Driver.Phoenix.Locator, as: PhoenixLocator
  alias Fluffy.Locator

  # Ignore strings, comments and escaped characters when replacing pseudo-classes.
  @css_tokens ~r/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\/\*.*?\*\/|\\.|:checked(?![\w-])/is

  def resolve(document, locator, checked_ids) do
    marker = "data-fluffy-checked-#{System.unique_integer([:positive, :monotonic])}"
    rewritten = rewrite(locator, marker)

    if rewritten == locator do
      PhoenixLocator.resolve(document, locator, checked_ids)
    else
      # Project current user-input state for this query only. Keep the rendered
      # attributes intact: [checked]/[selected] describe defaults, :checked the
      # current property. Return original nodes so actions and diagnostics never
      # observe the private marker or a replacement document.
      checked_ids = checked_ids.()
      {tree, _next_id} = document |> LazyHTML.to_tree() |> mark(checked_ids, marker, 0)
      index = Aria.for_document(document).index
      originals = Map.new(DocumentIndex.with_entries(index, LazyHTML.query(document, "*")), &{elem(&1, 0).id, &1})

      tree
      # With a comment before <html>, LazyHTML takes a tree for a fragment and leaves <html>
      # out of its CSS paths.
      |> Enum.drop_while(&match?({:comment, _content}, &1))
      |> LazyHTML.from_tree()
      |> PhoenixLocator.resolve_uncached(rewritten, fn -> checked_ids end)
      |> Enum.map(fn {node, _element} -> Map.fetch!(originals, node.id) end)
    end
  end

  defp rewrite(%Locator{} = locator, marker) do
    %{locator | operations: Enum.map(locator.operations, &rewrite_operation(&1, marker))}
  end

  defp rewrite_operation({:css, selector}, marker) do
    selector =
      Regex.replace(@css_tokens, selector, fn token ->
        if String.downcase(token) == ":checked", do: "[#{marker}]", else: token
      end)

    {:css, selector}
  end

  defp rewrite_operation({:filter, options}, marker) do
    {:filter,
     Enum.map(options, fn
       {key, %Locator{} = child} -> {key, rewrite(child, marker)}
       option -> option
     end)}
  end

  defp rewrite_operation({operation, %Locator{} = child}, marker) when operation in [:and, :or] do
    {operation, rewrite(child, marker)}
  end

  defp rewrite_operation({:within, %Locator{} = parent, %Locator{} = child}, marker) do
    {:within, rewrite(parent, marker), rewrite(child, marker)}
  end

  defp rewrite_operation(operation, _marker), do: operation

  # DocumentIndex assigns IDs in element preorder, including inert descendants.
  defp mark(nodes, checked_ids, marker, next_id) do
    Enum.map_reduce(nodes, next_id, fn
      {tag, attributes, children}, id when is_binary(tag) ->
        attributes = if MapSet.member?(checked_ids, id), do: [{marker, ""} | attributes], else: attributes
        {children, next_id} = mark(children, checked_ids, marker, id + 1)
        {{tag, attributes, children}, next_id}

      node, id ->
        {node, id}
    end)
  end
end
