import Config

alias Ecto.Adapters.SQL.Sandbox
alias Fluffy.Support.Repo
alias Fluffy.Support.RepoTwo
alias Fluffy.Support.Web.Endpoint

browser_engine =
  case System.get_env("FLUFFY_BROWSER", "chromium") do
    "chromium" -> :chromium
    "firefox" -> :firefox
    "webkit" -> :webkit
    unsupported -> raise "unsupported FLUFFY_BROWSER: #{inspect(unsupported)}"
  end

config :fluffy, Endpoint,
  adapter: Bandit.PhoenixAdapter,
  http: [ip: {127, 0, 0, 1}, port: 0],
  live_view: [signing_salt: "fluffy-live-view"],
  pubsub_server: Fluffy.TestPubSub,
  render_errors: [formats: [html: Fluffy.Support.Web.ErrorHTML], layout: false],
  secret_key_base: String.duplicate("fluffy-secret-", 8),
  server: true,
  url: [host: "127.0.0.1", port: 0, scheme: "http"]

config :fluffy, Fluffy.Sandbox,
  header: "user-agent",
  sandbox: Fluffy.Support.Sandbox

config :fluffy, Repo,
  pool: Sandbox,
  pool_size: System.schedulers_online() * 2,
  database: System.get_env("FLUFFY_DB_NAME", "postgres"),
  hostname: System.get_env("FLUFFY_DB_HOST", "127.0.0.1"),
  password: System.get_env("FLUFFY_DB_PASSWORD", "postgres"),
  port: String.to_integer(System.get_env("FLUFFY_DB_PORT", "5432")),
  username: System.get_env("FLUFFY_DB_USER", "postgres")

config :fluffy, RepoTwo,
  pool: Sandbox,
  pool_size: System.schedulers_online() * 2,
  database: System.get_env("FLUFFY_DB_NAME", "postgres"),
  hostname: System.get_env("FLUFFY_DB_HOST", "127.0.0.1"),
  password: System.get_env("FLUFFY_DB_PASSWORD", "postgres"),
  port: String.to_integer(System.get_env("FLUFFY_DB_PORT", "5432")),
  username: System.get_env("FLUFFY_DB_USER", "postgres")

config :fluffy,
  ecto_repos: [Repo, RepoTwo],
  endpoint: Endpoint

# A failing browser action or navigation fails in 15 s, not at the test's timeout, as a loaded
# machine may take long but not that long. Phoenix sessions keep Fluffy's own, 1 s by default.
config :playwright, :test,
  browser_name: browser_engine,
  headless: true,
  action_timeout: 15_000,
  navigation_timeout: 15_000,
  # The tests write their baselines on first use: written and passed, not failed at the test's end.
  update_snapshots: :missing

# CI keeps each failed test's trace and a screenshot of its pages in FLUFFY_ARTIFACT_DIR, as
# playwright_ex's recommended setup (and installation.md's): also a first failure, and whichever
# way the retry runs (RWX's Captain retries by location, not `--failed`).
if artifact_dir = System.get_env("FLUFFY_ARTIFACT_DIR") do
  config :playwright, :test, output_dir: artifact_dir, screenshot: :only_on_failure, trace: :retain_on_failure
end

config :logger, level: :warning
