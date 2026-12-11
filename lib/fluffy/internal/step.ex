defmodule Fluffy.Internal.Step do
  @moduledoc false
  # A public call as a boxed step of the running test (`Playwright.Test.step/3` with `box: true`),
  # so the trace, the report and the stacktrace of its error point at the test's line, not into
  # Fluffy. Playwright.Test cuts the boxed stack just after the step's call site, so `boxed/2`
  # must expand in the public function the test calls, or in a function it tail-calls: each
  # frame left between the step and the test would take the step's location instead.

  alias Fluffy.Locator

  @list_limit 10
  @description_limit 100
  @assertion_limit 200

  @doc """
  Runs `body` as a boxed step titled `title`, or just runs it outside a running test (the step
  would raise there), where nothing records steps. `title` is only evaluated in a test.
  """
  defmacro boxed(title, do: body) do
    quote do
      require Playwright.Test

      body = fn -> unquote(body) end

      if Fluffy.Internal.Step.recording?(),
        do: Playwright.Test.step(unquote(title), body, box: true),
        else: body.()
    end
  end

  # `Playwright.Test.step/3`'s own check (`TestInfo.current/0`, of the pinned PlaywrightEx): a
  # registered test that is still running, also from a process with it in `$callers`.
  @doc false
  def recording?, do: Playwright.Test.TestInfo.current() != nil

  @doc """
  The title of the call `name` with `arguments`, as the code would read:
  `click by_role(:button, name: "Sign up")`.
  """
  def title(name, arguments \\ [])
  def title(name, []), do: name
  def title(name, arguments), do: name <> " " <> Enum.map_join(arguments, ", ", &describe/1)

  @doc "An assertion's title: `kind` and the expectation's description, cut short as `title/2` cuts arguments."
  def assertion_title(kind, description) do
    if String.length(description) > @assertion_limit,
      do: "#{kind} #{String.slice(description, 0, @assertion_limit)}…",
      else: "#{kind} #{description}"
  end

  defp describe(%Locator{} = locator), do: Locator.Internal.describe(locator)
  defp describe(%Fluffy.FileChooser{}), do: "file chooser"
  # Its name only: the trace leaves upload contents out.
  defp describe(%Fluffy.FilePayload{name: name}), do: "%Fluffy.FilePayload{name: #{inspect(name)}}"

  # Each element on its own, so a payload in any list, even an invalid one, shows its name only.
  defp describe(list) when is_list(list) and list != [] do
    if List.improper?(list) do
      "[…]"
    else
      {shown, rest} = Enum.split(list, @list_limit)
      "[" <> Enum.map_join(shown, ", ", &describe/1) <> if(rest == [], do: "]", else: ", …]")
    end
  end

  defp describe(value), do: value |> redact() |> inspect(limit: @list_limit, printable_limit: @description_limit)

  # Upload contents in any other value, such as an invalid selection, which raises after its title.
  defp redact(%Fluffy.FilePayload{} = payload), do: %{payload | bytes: :redacted}
  defp redact(list) when is_list(list), do: if(List.improper?(list), do: :redacted, else: Enum.map(list, &redact/1))
  defp redact(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> redact() |> List.to_tuple()

  defp redact(map) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {key, value} -> {redact(key), redact(value)} end)

  defp redact(value), do: value
end
