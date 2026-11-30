defmodule Fluffy.PlaywrightReleaseTest do
  use ExUnit.Case, async: true

  @tag :tmp_dir
  test "setup can be retried and raising the declared floor writes notes once even when the lock is current", %{
    tmp_dir: dir
  } do
    lock = ~s(  "playwright": {:hex, :playwright_ex, "1.0.0"},\n)

    originals = %{
      "mix.exs" => ~s(  {:playwright, "~> 1.0.0", hex: :playwright_ex},\n),
      "mix.lock" => lock,
      "mix.lock.oldest" => lock,
      "integration/consumer/mix.lock" => lock,
      "CHANGELOG.md" => "## Unreleased\n",
      "docs/installation.md" => ~s({:playwright, "~> 1.0.0", hex: :playwright_ex}\n{:phoenix, "~> 1.0.0"}\n),
      "usage-rules.md" => ~s({:playwright, "~> 1.0.0", hex: :playwright_ex, only: :test}\n)
    }

    for {path, content} <- originals do
      path = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
    end

    File.mkdir_p!(Path.join(dir, "dev"))
    script = Path.join(dir, "dev/playwright_release.exs")
    File.cp!("dev/playwright_release.exs", script)
    mix = Path.join(dir, "mix")

    File.write!(mix, """
    #!/bin/sh
    case "$1" in
      deps.update) sed 's/1\\.0\\.0/1.0.1/g' mix.lock > mix.lock.new && mv mix.lock.new mix.lock ;;
      setup) test ! -f fail-setup ;;
    esac
    """)

    File.chmod!(mix, 0o755)
    env = [{"PATH", "#{Path.expand(dir)}:#{System.fetch_env!("PATH")}"}, {"ERL_FLAGS", "+S 2"}]
    prepare = fn -> System.cmd("elixir", [script, "prepare", "1.0.1"], env: env, stderr_to_stdout: true) end
    failure = Path.join(dir, "fail-setup")
    File.touch!(failure)
    assert {output, 1} = prepare.()
    assert output =~ "mix setup failed"
    for {path, content} <- originals, do: assert(File.read!(Path.join(dir, path)) == content)

    File.rm!(failure)
    # A compatible dependency refresh can advance the lock without changing the declared floor.
    File.write!(Path.join(dir, "mix.lock"), String.replace(lock, "1.0.0", "1.0.1"))

    for _attempt <- 1..2 do
      assert {_, 0} = prepare.()

      for {path, original} <- originals do
        expected =
          case path do
            "CHANGELOG.md" -> "## Unreleased\n\n- Requires PlaywrightEx 1.0.1.\n"
            "docs/installation.md" -> ~s({:playwright, "~> 1.0.1", hex: :playwright_ex}\n{:phoenix, "~> 1.0.0"}\n)
            _ -> String.replace(original, "1.0.0", "1.0.1")
          end

        assert File.read!(Path.join(dir, path)) == expected
      end
    end
  end
end
