defmodule Fluffy.Support.PlaywrightMembersTest do
  use ExUnit.Case, async: true

  alias Fluffy.Options
  alias Fluffy.Support.PlaywrightMembers

  # Like `mix playwright.parity`, for Fluffy's coverage of the Playwright facade.
  @modules [
    Playwright.Locator,
    Playwright.Expect,
    Playwright.Page,
    Playwright.Frame,
    Playwright.FrameLocator,
    Playwright.BrowserContext,
    Playwright.Keyboard,
    Playwright.Mouse,
    Playwright.Touchscreen,
    Playwright.Dialog,
    Playwright.Download,
    Playwright.FileChooser,
    Playwright.Request,
    Playwright.Response,
    Playwright.Route,
    Playwright.ConsoleMessage,
    Playwright.WebError,
    Playwright.Clock,
    Playwright.Tracing
  ]

  test "the table covers exactly the facade modules" do
    assert Enum.sort(Map.keys(PlaywrightMembers.members())) == Enum.sort(@modules)

    assert Enum.sort(Map.keys(PlaywrightMembers.events())) ==
             Enum.sort(Enum.filter(@modules, &(upstream_events(&1) != [])))
  end

  for module <- @modules do
    test "every member of #{inspect(module)} is classified once" do
      module = unquote(module)
      classified = classified(PlaywrightMembers.members(), module)
      assert_classified(module, upstream_members(module), classified, "member")
    end
  end

  test "every event is classified once" do
    for {module, _groups} <- PlaywrightMembers.events() do
      assert_classified(module, upstream_events(module), classified(PlaywrightMembers.events(), module), "event")
    end
  end

  test "wrapped and renamed members name existing Fluffy functions" do
    for {module, kind, table} <- [
          {nil, :member, PlaywrightMembers.members()},
          {:event, :event, PlaywrightMembers.events()}
        ],
        {upstream, _groups} <- table,
        {name, classification} <- classified(table, upstream) do
      counterparts = PlaywrightMembers.counterparts(module || upstream)

      case classification do
        :wrapped ->
          assert Enum.any?(counterparts, &exists?(&1, name)),
                 "#{inspect(upstream)} #{kind} #{name} is :wrapped, but none of #{inspect(counterparts)} has it"

        {:renamed, {target, fun, arity}} ->
          Code.ensure_loaded!(target)

          assert documented?(target, fun, arity),
                 "#{inspect(upstream)}.#{name} is renamed to #{inspect(target)}.#{fun}/#{arity}, which is not public"

        {class, reason} when class in [:unwrap, :denied, :na] and is_binary(reason) ->
          :ok
      end
    end
  end

  test "every option of a wrapped or renamed call is accounted for" do
    actions =
      for {action, {module, fun, _}} <- Options.native_actions() ++ Options.playwright_actions(), into: MapSet.new() do
        accepted = Keyword.keys(Options.action_schema(action).schema)
        assert upstream_options(module, fun) -- (accepted ++ [:no_wait_after, :signal]) == []
        {module, fun}
      end

    expectations =
      for {_, {module, fun, _, _}} <- Options.native_expectations(), into: actions, do: {module, fun}

    # NativeOptionsTest checks each locator factory and expectation key.
    factories =
      for {_, {_, fun, _, _}} <- Options.native_locators(),
          module <- [Playwright.Locator, Playwright.Page, Playwright.FrameLocator],
          into: expectations,
          do: {module, fun}

    remaining =
      for {module, _groups} <- PlaywrightMembers.members(),
          {fun, classification} <- classified(PlaywrightMembers.members(), module),
          classification == :wrapped or match?({:renamed, _}, classification),
          {module, fun} not in factories,
          keys = upstream_options(module, fun),
          keys != [],
          into: %{} do
        {{module, fun}, Enum.sort(keys)}
      end

    expected =
      for {Playwright.Expect, fun} <- expectations,
          negated = :"not_#{fun}",
          Keyword.has_key?(Playwright.Expect.__info__(:functions), negated),
          into: PlaywrightMembers.other_options(),
          do: {{Playwright.Expect, negated}, Enum.sort(upstream_options(Playwright.Expect, fun))}

    for member <- Enum.uniq(Map.keys(remaining) ++ Map.keys(expected)) do
      actual = Map.get(remaining, member, [])
      reviewed = Map.get(expected, member, [])

      assert actual == reviewed,
             "Review #{inspect(member)} in Fluffy.Options or PlaywrightMembers.other_options/0: " <>
               "added #{inspect(actual -- reviewed)}, removed #{inspect(reviewed -- actual)}"
    end
  end

  defp assert_classified(module, upstream, classified, kind) do
    names = Enum.map(classified, &elem(&1, 0))
    duplicates = names -- Enum.uniq(names)
    assert duplicates == [], "#{inspect(module)} classifies #{kind}s more than once: #{inspect(duplicates)}"

    missing = upstream -- names

    assert missing == [],
           "classify the #{inspect(module)} #{kind}s #{inspect(missing)} in Fluffy.Support.PlaywrightMembers"

    stale = names -- upstream

    assert stale == [],
           "#{inspect(module)} has no #{kind}s #{inspect(stale)}; drop them from Fluffy.Support.PlaywrightMembers"
  end

  defp classified(table, module) do
    for {names, classification} <- Map.fetch!(table, module), name <- names, do: {name, classification}
  end

  defp upstream_members(module) do
    for {name, _arity} <- module.__info__(:functions),
        name = Atom.to_string(name),
        not String.starts_with?(name, "__"),
        not String.ends_with?(name, "!"),
        uniq: true,
        do: String.to_atom(name)
  end

  defp upstream_events(module) do
    {:ok, types} = Code.Typespec.fetch_types(module)

    case for({:type, {:event, type, []}} <- types, do: type) do
      [type] -> union_atoms(type)
      [] -> []
    end
  end

  defp union_atoms({:type, _line, :union, types}), do: Enum.flat_map(types, &union_atoms/1)
  defp union_atoms({:atom, _line, atom}), do: [atom]

  defp upstream_options(module, fun) do
    if function_exported?(Code.ensure_loaded!(module), :__options__, 1) do
      try do
        module |> apply(:__options__, [fun]) |> Keyword.keys()
      rescue
        FunctionClauseError -> []
      end
    else
      []
    end
  end

  # A documented function or macro, or a field of a value struct.
  defp exists?(module, name) do
    documented?(module, name, :any) or
      (function_exported?(Code.ensure_loaded!(module), :__struct__, 0) and Map.has_key?(module.__struct__(), name))
  end

  defp documented?(module, name, arity) do
    {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(module)

    Enum.any?(docs, fn {{kind, doc_name, doc_arity}, _, _, doc, _} ->
      kind in [:function, :macro] and doc_name == name and arity in [:any, doc_arity] and doc != :hidden
    end)
  end
end
