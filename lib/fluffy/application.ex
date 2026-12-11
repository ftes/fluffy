defmodule Fluffy.Application do
  @moduledoc false

  use Application

  # Browsers come from Playwright.Test's pool, which starts on first use and stops its
  # drivers after the suite.
  @impl true
  def start(_type, _args) do
    # Fluffy's frames are library frames, as Playwright's: its steps (`Fluffy.Internal.Step`) and
    # Playwright's inside them are located at the test's call. In Fluffy's own tests, that hides
    # the frames of `test/support` too, which is compiled into the app.
    Playwright.Test.add_library_apps([:fluffy])
    Fluffy.Sandbox.config()
    _config = Fluffy.Options.config!()
    Fluffy.ServerTrace.attach()

    Supervisor.start_link(
      [
        # First: LiveViews link to it, so a later child's restart mustn't restart it.
        {Registry, keys: :duplicate, name: Fluffy.Sandbox.Registry},
        {Task.Supervisor, name: Fluffy.TaskSupervisor},
        {DynamicSupervisor, strategy: :one_for_one, name: Fluffy.SessionRuntime.Supervisor}
      ],
      strategy: :rest_for_one,
      name: Fluffy.Supervisor
    )
  end
end
