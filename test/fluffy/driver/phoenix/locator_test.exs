defmodule Fluffy.Driver.Phoenix.LocatorTest do
  use ExUnit.Case, async: true

  import Fluffy.Locator

  alias Fluffy.Driver.Phoenix.ClientDOM

  # LazyHTML's dirty NIFs that look up elements. Each call is slow under concurrency.
  @dirty_nifs [:css_path, :nth_child, :parent_node, :query]

  for {name, selector} <- [{"CSS", "td"}, {"checked", "td:not(:checked)"}] do
    test "a filtered #{name} query makes as many dirty NIF calls for any matches, depth and filters" do
      owls = unquote(selector) |> by_css() |> or_(by_css("th")) |> filter(has_text: "Owl")
      more_filters = owls |> filter(visible: true) |> filter(has_not_text: "Toad", visible: true)

      calls = dirty_nif_calls(table(1, 1), owls, 1)

      assert calls > 0
      assert dirty_nif_calls(table(20, 10), more_filters, 20) == calls
    end
  end

  defp table(rows, depth) do
    String.duplicate("<div>", depth) <>
      "<table>" <> String.duplicate("<tr><td>Owl</td></tr>", rows) <> "</table>" <> String.duplicate("</div>", depth)
  end

  defp dirty_nif_calls(html, locator, matches) do
    Code.ensure_loaded!(LazyHTML.NIF)
    trace = :trace.session_create(:dirty_nif_calls, self(), [])

    try do
      for nif <- @dirty_nifs, do: :trace.function(trace, {LazyHTML.NIF, nif, :_}, true, [])

      # A process cannot receive its own trace messages.
      task =
        Task.async(fn ->
          client_dom = ClientDOM.from_document(html)
          1 = :trace.process(trace, self(), true, [:call])
          length(ClientDOM.targets(client_dom, locator))
        end)

      assert Task.await(task) == matches
      delivered = :trace.delivered(trace, task.pid)
      assert_receive {:trace_delivered, _pid, ^delivered}
      count_calls(task.pid, 0)
    after
      :trace.session_destroy(trace)
    end
  end

  defp count_calls(pid, count) do
    receive do
      {:trace, ^pid, :call, _call} -> count_calls(pid, count + 1)
    after
      0 -> count
    end
  end
end
