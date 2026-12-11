defmodule Fluffy.Internal.Step do
  @moduledoc false
  # A public call as a step of the running test (`Playwright.Test.step/3`), titled after the call
  # and located at the test's line: Fluffy's frames are library frames
  # (`Playwright.Test.add_library_apps/1` in `Fluffy.Application`), so the step's location, and
  # those of Playwright's steps inside it, are the first frame outside Fluffy. It isn't boxed:
  # a box would cut the stack of its error at the test, and on Phoenix the app's code runs in
  # the test's process, so its frames would go.

  alias Fluffy.Locator

  @list_limit 10
  @description_limit 100
  @assertion_limit 200

  @doc """
  Runs `body` as a step titled `title`, or just runs it outside a running test (the step would
  raise there), where nothing records steps. `title` is only evaluated in a test.
  """
  defmacro as_step(title, do: body) do
    quote do
      require Playwright.Test

      body = fn -> unquote(body) end

      if Fluffy.Internal.Step.recording?(),
        do: Playwright.Test.step(unquote(title), body, []),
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
