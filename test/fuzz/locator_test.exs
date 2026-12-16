defmodule Fluffy.Fuzz.Locator do
  @moduledoc false
  use ExUnit.Case
  use Playwright.Test
  use ExFuzz

  import Fluffy.Locator
  import Fluffy.Support.Case, only: [session_for_html: 2, set_html: 2]

  @moduletag skip: if(not Fluffy.Support.Case.playwright_engine?(:chromium), do: "seed replay uses Chromium")

  setup do
    [static: Fluffy.start_session(:phoenix), chromium: session_for_html(:playwright, "")]
  end

  fuzz "locator",
       query <- member_of([:button, :hidden, :disabled, :textbox, :label, :text, :visible, :either]),
       exact <- boolean(),
       rows <- binary(max_length: 5),
       %{static: static, chromium: chromium},
       seeds: [
         {:button, true, <<2, 3, 4, 5, 6>>},
         {:hidden, true, <<66, 131, 196>>},
         {:disabled, false, <<32, 33, 2, 39>>},
         {:textbox, true, <<0, 7, 2, 3, 4>>},
         {:label, false, <<3, 5, 6, 7, 65>>},
         {:text, true, <<0, 8, 16, 24>>},
         {:visible, false, <<64, 128, 192, 24>>},
         {:either, true, <<2, 1, 2>>},
         {:button, true, <<0>>},
         {:button, true, <<9>>},
         {:textbox, true, <<130>>},
         {:button, true, <<35>>},
         {:hidden, true, <<36>>},
         {:button, true, <<96>>},
         {:textbox, true, <<5>>},
         {:label, true, <<22>>},
         {:textbox, true, <<23>>}
       ] do
    generated = rows |> :binary.bin_to_list() |> Enum.with_index() |> Enum.map_join(&row/1)

    # A matching row outside the scope catches leaks. The fixed row inside guarantees
    # a hit even for empty inputs, so two empty result sets cannot pass.
    html = """
    <span id="owl" hidden>Owl</span><span id="post">Post</span>
    <section>#{row({32, "outside"})}</section>
    <section><i>Hogwarts</i>#{generated}#{graph(rows)}#{row({32, "inside"})}</section>
    """

    scope = filter(by_css("section"), has: by_text("Hogwarts"))
    locator = locator(scope, query, exact)
    expected = ids(set_html(chromium, html), locator)
    actual = ids(set_html(static, html), locator)

    assert Enum.all?(expected, &is_binary/1), html
    assert Enum.any?(expected, &String.ends_with?(&1, "-inside")), html
    refute Enum.any?(expected, &String.ends_with?(&1, "-outside")), html
    assert actual == expected, "#{inspect(locator)}\nStatic: #{inspect(actual)}\nChromium: #{inspect(expected)}\n#{html}"
  end

  # Reuse the first byte to keep existing corpus entries and their rows intact.
  defp graph(<<>>), do: ""

  defp graph(<<chain::1, root::1, child::1, source::2, shape::3, _rest::binary>>) do
    nested = if chain == 1, do: ~s(aria-labelledby="other"), else: ""
    outer = if root == 1, do: "hidden", else: ""
    inner = if child == 1, do: ~s(aria-hidden="true"), else: ""
    label = elem({"", ~s(aria-label="Owl"), ~s(aria-label="Owl Post"), ~s(aria-label="Howler")}, source)

    refs = fn id ->
      elem(
        {"route", "#{id} post", "route tail", "tail route", "route route", "missing route", "empty", "missing"},
        shape
      )
    end

    """
    <span id="other">Howler</span><span id="empty"></span>
    <span id="route" #{nested} #{outer}>Owl <span id="tail" #{inner}>Post</span></span>
    <button id="send" #{label} aria-labelledby="#{refs.("send")}">Deliver</button>
    <label id="bird-label" for="bird">Hedwig</label>
    <input id="bird" #{label} aria-labelledby="#{refs.("bird")}">
    """
  end

  defp ids(session, locator) do
    for match <- Fluffy.all(session, locator), do: Fluffy.get_attribute(session, match, "id")
  end

  defp locator(scope, query, exact) do
    name = if exact, do: "Owl Post", else: "owl"

    case query do
      :button -> by_role(scope, :button, name, exact: exact)
      :hidden -> by_role(scope, :button, name, exact: exact, include_hidden: true)
      :disabled -> by_role(scope, :button, name, exact: exact, disabled: true)
      :textbox -> by_role(scope, :textbox, name, exact: exact)
      :label -> by_label(scope, name, exact: exact)
      :text -> by_text(scope, name, exact: exact)
      :visible -> filter(by_text(scope, name, exact: exact), visible: true)
      :either -> or_(by_role(scope, :button, name, exact: exact), by_label(scope, name, exact: exact))
    end
  end

  defp row({byte, id}) do
    <<visibility::2, disabled::1, space::2, kind::3>> = <<byte>>
    # Phoenix checks structural visibility, not CSS (docs/assertions.md).
    wrapper = elem({"", "hidden", ~s(aria-hidden="true"), ~s(aria-hidden="false")}, visibility)
    state = if disabled == 1, do: "disabled", else: ""
    text = "Owl" <> elem({" ", "\n\t ", "&nbsp;", "&#x200B; "}, space) <> "Post"

    name =
      elem(
        {"", ~s(aria-label="#{text}"), ~s(aria-labelledby="owl post"), ~s(aria-labelledby="post owl"),
         ~s(aria-label="Howler" aria-labelledby="owl post"), ~s(aria-label="Owl Post Express"),
         ~s(aria-labelledby="missing" aria-label="#{text}"), ""},
        kind
      )

    input = ~s(<input id="input-#{id}" #{name} #{state}>)

    field =
      if rem(kind, 2) == 0,
        do: ~s(<label id="label-#{id}" for="input-#{id}">#{text}</label>#{input}),
        else: ~s(<label id="label-#{id}">#{text}#{input}</label>)

    """
    <div #{wrapper}>
      <button id="button-#{id}" #{state} #{name}>#{text}</button>
      #{field}
      <p id="text-#{id}">#{text}</p>
    </div>
    """
  end
end
