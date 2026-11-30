defmodule Fluffy.PlaywrightReleaseTest do
  use ExUnit.Case, async: true

  @tag :tmp_dir
  test "failed setup restores the original release, and retries write its notes once", %{tmp_dir: dir} do
    lock = ~s(  "playwright": {:hex, :playwright_ex, "1.0.0"},\n)

    originals = %{
      "mix.exs" => ~s(  {:playwright, "~> 1.0.0", hex: :playwright_ex},\n),
      "mix.lock" => lock,
      "mix.lock.oldest" => lock,
      "integration/consumer/mix.lock" => lock,
      "CHANGELOG.md" => "## Unreleased\n",
      "docs/installation.md" => "~> 1.0.0\n",
      "usage-rules.md" => "~> 1.0.0\n"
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
      deps.update) sed 's/1\\.0\\.0/1.1.0/g' mix.lock > mix.lock.new && mv mix.lock.new mix.lock ;;
      setup) test ! -f fail-setup ;;
    esac
    """)

    File.chmod!(mix, 0o755)
    env = [{"PATH", "#{Path.expand(dir)}:#{System.fetch_env!("PATH")}"}, {"ERL_FLAGS", "+S 2"}]
    prepare = fn -> System.cmd("elixir", [script, "prepare", "1.1.0"], env: env, stderr_to_stdout: true) end
    failure = Path.join(dir, "fail-setup")
    File.touch!(failure)
    assert {output, 1} = prepare.()
    assert output =~ "mix setup failed"
    for {path, content} <- originals, do: assert(File.read!(Path.join(dir, path)) == content)

    File.rm!(failure)

    for _attempt <- 1..2 do
      assert {_, 0} = prepare.()

      for {path, original} <- originals do
        expected =
          if path == "CHANGELOG.md",
            do: "## Unreleased\n\n- Requires PlaywrightEx 1.1.0.\n",
            else: String.replace(original, "1.0.0", "1.1.0")

        assert File.read!(Path.join(dir, path)) == expected
      end
    end
  end
end
