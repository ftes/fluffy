defmodule Fluffy do
  @moduledoc """
  Pipeable feature testing for Phoenix applications.

  Start a session with the Phoenix (`:phoenix`) or Playwright (`:playwright`)
  backend, then compose locators, actions, assertions, and event waits. Use
  `Fluffy.Assert` for ExUnit-style assertions. The Phoenix backend selects its
  Static (`Phoenix.ConnTest`) or LiveView
  (`Phoenix.LiveViewTest`) driver for each page; the Playwright backend uses the
  Playwright driver.

  For the imports used below, see [Your first test](usage.md#your-first-test).

  Configuration is Playwright Test's, with `config :fluffy` only for what Playwright has no
  concept of; see [Configuration](installation.md#configuration).

      start_session(:phoenix)
      |> visit("/creatures/new")
      |> fill(by_label("Name"), "Basilisk")
      |> click(button("Register"))
      |> assert_has(by_text("Creature registered"))

  Unless a function documents additional entries, action, assertion, reload,
  and event-wait option lists accept:

  #{NimbleOptions.docs(Fluffy.Options.action_schema())}
  """
  @moduledoc groups: [
               "Lifecycle and navigation",
               "Actions",
               "Reads",
               "Cookies",
               "Events",
               "Diagnostics and native access"
             ]

  import Fluffy.Internal.Step, only: [as_step: 2]

  alias Fluffy.Backend
  alias Fluffy.Event
  alias Fluffy.Event.Pending
  alias Fluffy.Internal.SessionCookie
  alias Fluffy.Internal.Step
  alias Fluffy.SelectedFile
  alias Fluffy.Session

  @native_values [Fluffy.Download, Fluffy.FileChooser]

  @typedoc "A browser value that `unwrap_and_return/2` resolves to its Playwright counterpart."
  @type native_value :: Fluffy.Download.t() | Fluffy.FileChooser.t()

  @doc group: "Lifecycle and navigation"
  @doc """
  Starts an isolated `:phoenix` or `:playwright` session.

  Configure the application endpoint once with
  `config :fluffy, endpoint: MyAppWeb.Endpoint`. The session base URL is the endpoint's
  `url` host, on the scheme and port of its HTTP listener, else its HTTPS one. Playwright's `base_url` (`config :playwright, :test` or
  the test's `Playwright.Test.use/1`) overrides it, a session's `:endpoint` overrides that with
  its own URL, and a session's `:base_url` overrides all of them
  ([Configuration](installation.md#configuration)).

  ## Options

  #{NimbleOptions.docs(Fluffy.Options.session_schema())}
  """
  @type backend :: :phoenix | :playwright
  @type action_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema()))
  @type wait_for_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:wait_for)))
  @type click_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:click)))
  @type fill_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:fill)))
  @type clear_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:clear)))
  @type check_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:check)))
  @type uncheck_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:uncheck)))
  @type set_checked_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:set_checked)))
  @type select_option_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:select_option)))
  @type press_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:press)))
  @type text_content_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:text_content)))
  @type get_attribute_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:get_attribute)))
  @type input_value_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:input_value)))
  @type content_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:content)))
  @type reload_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.action_schema(:reload)))
  @type file_input_option :: unquote(NimbleOptions.option_typespec(Fluffy.Options.file_input_schema()))
  @type session_option ::
          unquote(NimbleOptions.option_typespec(Fluffy.Options.session_schema()))

  @spec start_session(backend(), [session_option()]) :: Session.t()
  def start_session(backend, options \\ []), do: Backend.start_session(backend, options)

  @doc group: "Lifecycle and navigation"
  @doc "Closes a session and its resources. Returns `:ok`."
  @spec close_session(Session.t()) :: :ok
  def close_session(%Session{} = session), do: Backend.close_session(session)

  @doc group: "Diagnostics and native access"
  @doc """
  Opens a temporary HTML snapshot of the active page in your default browser.

  Returns the unchanged session so it can be used in a pipeline. Static and
  LiveView pages resolve local assets through the session endpoint; LiveView
  snapshots show the full page, including the root layout and portal content.
  Playwright pages resolve assets against the page URL. Scripts are removed. This is an HTML snapshot, not an offline archive:
  browser resources must remain accessible, and DOM properties such as unsaved
  input values, canvas contents, and shadow roots are not serialized.

  The temporary file remains available after the session closes.

      session
      |> visit("/chamber")
      |> open_browser()
  """
  @spec open_browser(Session.t()) :: Session.t()
  def open_browser(%Session{} = session), do: open_browser(session, &Fluffy.OpenBrowser.open/1)

  @doc group: "Diagnostics and native access"
  @doc """
  Runs `fun` with the session as a step of the test, titled `title`, and returns the
  session `fun` returns, for a pipeline:

      session
      |> visit("/potions/polyjuice")
      |> step("Brew Polyjuice Potion", fn session ->
        session
        |> fill(by_label("Boomslang skin"), "3")
        |> click(button("Brew"))
      end)

  It is `Playwright.Test.step/3` at this call, on every driver: the step, with the operations
  in it, is in the test's trace (`test.trace` in `trace.zip`), and steps nest.

  ## Options

  The options are `Playwright.Test.step/3`'s, such as `:box` and `:subtitle`, and it validates
  them. `:location` defaults to this call.
  """
  defmacro step(session, title, fun, options \\ []) do
    location = Macro.escape(%{file: __CALLER__.file, line: __CALLER__.line, column: 0})

    # `Playwright.Test.step/3` expands in the caller, so its call site, where `box:` cuts the
    # stack, is the caller's.
    quote do
      require Playwright.Test

      {title, body, options} =
        Fluffy.__step__(unquote(session), unquote(title), unquote(fun), unquote(options), unquote(location))

      Playwright.Test.step(title, body, options)
    end
  end

  @doc false
  def __step__(%Session{} = session, title, fun, options, location) when is_binary(title) and is_function(fun, 1) do
    body = fn ->
      case fun.(session) do
        %Session{} = session -> session
        other -> raise ArgumentError, "Fluffy.step/4: callback must return a Fluffy.Session, got: #{inspect(other)}"
      end
    end

    # `Playwright.Test.step/3` validates the options, and a later key wins: a caller's `:location`.
    {title, body, [location: location] ++ options}
  end

  @doc false
  @spec open_browser(Session.t(), (String.t() -> term())) :: Session.t()
  def open_browser(%Session{} = session, open_fun) when is_function(open_fun, 1) do
    dispatch_driver(session, :open_browser, [open_fun])
  end

  @doc group: "Lifecycle and navigation"
  @doc """
  Navigates the active page to `path` and returns the updated session.

  The Phoenix backend selects the Static or LiveView driver for the returned page.
  """
  def visit(%Session{} = session, path) do
    as_step Step.title("visit", [path]) do
      Backend.visit(session, path)
    end
  end

  @doc group: "Lifecycle and navigation"
  @doc """
  Reloads the active page's current document and returns the updated session.

  The Phoenix backend re-dispatches the current URL and selects the Static or
  LiveView driver for the returned page. The Playwright backend asks the active
  browser page to reload.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:reload)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:reload))}
  """
  @spec reload(Session.t(), [reload_option()]) :: Session.t()
  def reload(%Session{} = session, options \\ []) do
    as_step Step.title("reload") do
      options = Fluffy.Options.validate_action!(session, :reload, options)
      Backend.reload(session, options)
    end
  end

  @doc group: "Lifecycle and navigation"
  @doc """
  Returns the session's base URL, which `visit/2` resolves paths against.

  It is the counterpart of Playwright Test's `baseURL`, resolved as `start_session/2`
  describes, for building URLs such as a cookie's `url:`.
  """
  @spec base_url(Session.t()) :: String.t()
  def base_url(%Session{} = session), do: Backend.base_url(session)

  @doc group: "Cookies"
  @doc """
  Adds cookies to the session and returns it, as Playwright's `browserContext.addCookies`.

  A cookie map takes the keys of `Playwright.BrowserContext.add_cookies/2`: `name:`,
  `value:` and either `url:` or `domain:` and `path:`, with optional `expires:` (unix
  seconds, `-1` for a session cookie), `httpOnly:`, `secure:` and `sameSite:` (`"Strict"`,
  `"Lax"` or `"None"`). A `url:` makes a host-only cookie for its host and directory, secure
  for `https`; a `domain:` with a leading dot also matches its subdomains.
  For example, `/owlery/post` gives a path of `/owlery`, matching both `/owlery`
  and its descendants.

      add_cookies(session, [%{name: "house", value: "gryffindor", url: base_url(session)}])

  Every request made afterwards sends the cookies that match it, so add them before
  `visit/2` for the first request. To log in without the UI, use `add_session_cookie/3`.

  On Phoenix the session's cookie jar holds them; [Cookies](capabilities.md#cookies) says
  where it differs from a browser.
  """
  @spec add_cookies(Session.t(), [map()]) :: Session.t()
  def add_cookies(%Session{} = session, cookies) when is_list(cookies) do
    Backend.add_cookies(session, cookies)
  end

  @doc group: "Cookies"
  @doc """
  Adds the app's session cookie, holding `values` (a map or keyword list) as its session, and
  returns the session, so a test starts logged in without the login form, on both backends:

      start_session(:playwright)
      |> add_session_cookie(%{"user_token" => token})
      |> visit("/gringotts/vault")

  The cookie, for the host of `base_url/1` and added with `add_cookies/2`, is signed or
  encrypted with the endpoint's `Plug.Session` options and `secret_key_base`. It
  replaces the session's current one, as a fresh login does: the app's session then
  holds only `values`. Put it before `visit/2` for the first request, or between visits.

  The cookie has every attribute the endpoint's `Plug.Session` gives it, such as `secure:`,
  `same_site:`, `domain:` and `path:`.

  The `Plug.Session` options are the endpoint's `session_options/0`, which the endpoint
  defines with `def session_options, do: @session_options`
  ([Logging in](usage.md#logging-in)). On Playwright, the session's `endpoint:` or the
  configured endpoint signs the cookie, even when `base_url` points at another server.

  ## Options

  #{NimbleOptions.docs(Fluffy.Options.add_session_cookie_schema())}
  """
  @spec add_session_cookie(Session.t(), map() | keyword(), keyword()) :: Session.t()
  def add_session_cookie(%Session{} = session, values, options \\ []) when is_map(values) or is_list(values) do
    options = Fluffy.Options.validate_add_session_cookie!(options)
    cookie = SessionCookie.new!(Backend.endpoint(session), values, options[:session_options], base_url(session))
    add_cookies(session, [cookie])
  end

  @doc group: "Cookies"
  @doc """
  Returns the session's cookies, or those a request to one of `urls` would send, as
  Playwright's `browserContext.cookies`.

  Cookie maps have Playwright's keys: `name`, `value`, `domain` (with a leading dot when
  it matches subdomains too), `path`, `expires` (unix seconds, `-1` for a session cookie),
  `httpOnly`, `secure` and `sameSite`. As in Playwright, it has no timeout.
  """
  @spec cookies(Session.t(), String.t() | [String.t()] | nil) :: [map()]
  def cookies(%Session{} = session, urls \\ nil) do
    Backend.cookies(session, List.wrap(urls))
  end

  @doc group: "Cookies"
  @doc """
  Clears the session's cookies and returns the session, as Playwright's
  `browserContext.clearCookies`.

  The `name:`, `domain:` and `path:` filters, each a string or a regex, limit it to the
  cookies that match all of them:

      clear_cookies(session, name: ~r/^remember_/)
  """
  @spec clear_cookies(Session.t(), Playwright.BrowserContext.clear_cookies_options()) :: Session.t()
  def clear_cookies(%Session{} = session, options \\ []), do: Backend.clear_cookies(session, options)

  @doc group: "Diagnostics and native access"
  @doc """
  Runs a driver-specific native operation with the session's native counterpart
  and returns the reconciled session. Static callbacks receive the current
  `Plug.Conn` and must return an updated `Plug.Conn`. LiveView callbacks
  receive the current `Phoenix.LiveViewTest.View`, and Playwright callbacks
  receive the `Playwright.Page`. Successful LiveView and Playwright callback
  return values are ignored; `unwrap_and_return/2` returns the callback's
  result instead of the session. `Fluffy.Playwright.unwrap/3` passes a native
  locator instead. For the native value of a `Fluffy.Download`, use
  `unwrap_and_return/2`.

  Native operations are not cross-driver compatible. Prefer the shared
  Fluffy API whenever it covers the behavior under test.
  """
  @spec unwrap(Session.t(), (term() -> term())) :: Session.t()
  def unwrap(%Session{} = session, fun) when is_function(fun, 1), do: dispatch_driver(session, :unwrap, [fun])

  @doc group: "Diagnostics and native access"
  @doc """
  Runs `fun` with the session's native counterpart, like `unwrap/2`, and returns
  the callback's result instead of the session.

      html = unwrap_and_return(session, &Phoenix.LiveViewTest.render/1)
      title = unwrap_and_return(session, &Playwright.Page.title!/1)

  LiveView and Playwright reconcile as `unwrap/2` does, following redirects and
  navigation the callback causes, so keep using the same session afterwards. A
  Static callback may return anything: its `Plug.Conn` is not replaced and the
  page stays as it is. `Fluffy.Playwright.unwrap_and_return/3` passes a native
  locator instead.

  With a `Fluffy.Download` or `Fluffy.FileChooser`, `fun` receives its
  Playwright counterpart. A Phoenix download has none and raises `Fluffy.CapabilityError`.
  Other events deliver Playwright's values themselves.

      path = unwrap_and_return(download, &Playwright.Download.path!/1)
  """
  @spec unwrap_and_return(Session.t(), (term() -> result)) :: result when result: term()
  @spec unwrap_and_return(native_value(), (term() -> result)) :: result when result: term()
  def unwrap_and_return(%Session{} = session, fun) when is_function(fun, 1),
    do: dispatch_driver(session, :unwrap_and_return, [fun])

  def unwrap_and_return(%module{} = value, fun) when module in @native_values and is_function(fun, 1),
    do: fun.(native!(value))

  defp native!(%Fluffy.Download{native: nil}) do
    raise Fluffy.CapabilityError,
      capability: :playwright_only_api,
      operation: :unwrap_and_return,
      backend: :phoenix,
      detail: "a Phoenix download has no native counterpart"
  end

  # A value such as a download outlives its page but not its session.
  defp native!(%{native: native, page: page}) do
    Fluffy.Page.ensure_session!(page)
    native
  end

  @doc group: "Events"
  @doc """
  Waits for an event or a locator.

  With a `Fluffy.Event`, registers the wait immediately and returns a pending
  handle: await it once with `await/1`.

  With a `Fluffy.Locator`, waits until the locator reaches `state:`, by default
  `:visible`, and returns the session, as Playwright's `locator.waitFor()`. Like an
  action, it is strict: it fails for a locator that matches several elements.
  LiveView retries against fresh renders until `timeout:`, while Static, where nothing
  changes, checks once, as their actions and assertions do; visibility on both is
  structural ([Visibility and DOM presence](assertions.md#visibility-and-dom-presence)).
  `timeout:` defaults to the action timeout, and on Phoenix to `phoenix_backend_timeout`
  ([Timeouts](installation.md#timeouts)). Prefer an `expect` when asserting what the page shows.

      session |> wait_for(by_role(:dialog), state: :hidden) |> click(by_role(:button))

  ## Locator options

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:wait_for))}
  """
  @spec wait_for(Session.t(), Event.t(), [Event.option()]) :: Pending.t()
  @spec wait_for(Session.t(), Fluffy.Locator.t(), [wait_for_option()]) :: Session.t()
  def wait_for(session, target, options \\ [])

  def wait_for(%Session{} = session, %Event{} = event, options), do: Event.wait(session, event, options)

  def wait_for(%Session{} = session, %Fluffy.Locator{} = locator, options) do
    as_step Step.title("wait_for", [locator]) do
      options = Fluffy.Options.validate_action!(session, :wait_for, options)
      dispatch_driver(session, :wait_for, [locator, options])
    end
  end

  @doc group: "Events"
  @doc "Consumes a pending event and returns its value. Its deadline starts at registration."
  @spec await(Pending.t()) :: term()
  defdelegate await(pending), to: Pending

  @doc group: "Events"
  @doc "Registers a persistent handler. Handlers run independently, linked to the registering caller."
  @spec on(Session.t(), Event.t(), (term() -> term()), [{:scope, :page | :context}]) :: Session.t()
  def on(%Session{} = session, %Event{} = event, handler, options \\ []),
    do: Event.listen(session, event, handler, options, :on)

  @doc group: "Events"
  @doc "Registers a handler for the first matching event, removing it before invocation."
  @spec once(Session.t(), Event.t(), (term() -> term()), [{:scope, :page | :context}]) :: Session.t()
  def once(%Session{} = session, %Event{} = event, handler, options \\ []),
    do: Event.listen(session, event, handler, options, :once)

  @doc group: "Events"
  @doc "Removes the most recently registered listener matching this source, event type, and handler."
  @spec off(Session.t(), Event.t(), (term() -> term()), [{:scope, :page | :context}]) :: Session.t()
  def off(%Session{} = session, %Event{} = event, handler, options \\ []), do: Event.off(session, event, handler, options)

  @doc group: "Actions"
  @doc """
  Clicks one strict target.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:click)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:click))}
  """
  @spec click(Session.t(), Fluffy.Locator.t(), [click_option()]) :: Session.t()
  def click(%Session{} = session, locator, options \\ []) do
    as_step Step.title("click", [locator]) do
      options = Fluffy.Options.validate_action!(session, :click, options)
      dispatch_driver(session, :click, [locator, options])
    end
  end

  @doc group: "Actions"
  @doc """
  Submits one form through its native submission path.

  This is a semantic form action, not a synthetic keyboard event. Clicking a
  particular submit button remains the way to select a submitter and its
  `name`/`value` or override attributes.

  Playwright follows browser-native constraint validation. Static and LiveView
  deliberately bypass it and submit the current structural form state; use
  Playwright when the test concerns invalid events, validity UI, focus, or
  browser-blocked submission.
  """
  @spec submit(Session.t(), Fluffy.Locator.t(), [action_option()]) :: Session.t()
  def submit(%Session{} = session, locator, options \\ []) do
    as_step Step.title("submit", [locator]) do
      options = Fluffy.Options.validate_action!(options)
      dispatch_driver(session, :submit, [locator, options])
    end
  end

  @doc group: "Actions"
  @doc """
  Fills a control with the literal string representation of `value`.

  Accepts any value implementing `String.Chars`, including numbers, dates,
  and custom structs. Conversion uses `to_string/1`, without HTML escaping.

  Filling contenteditable elements requires Playwright. Static and LiveView
  support input and textarea controls.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:fill)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:fill))}
  """
  @spec fill(Session.t(), Fluffy.Locator.t(), String.Chars.t(), [fill_option()]) :: Session.t()
  def fill(%Session{} = session, locator, value, options \\ []) do
    as_step Step.title("fill", [locator, value]) do
      options = Fluffy.Options.validate_action!(session, :fill, options)
      dispatch_driver(session, :fill, [locator, to_string(value), options])
    end
  end

  @doc group: "Actions"
  @doc """
  Clears a text input or textarea, like `fill/4` with an empty string.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:clear)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:clear))}
  """
  @spec clear(Session.t(), Fluffy.Locator.t(), [clear_option()]) :: Session.t()
  def clear(%Session{} = session, locator, options \\ []) do
    as_step Step.title("clear", [locator]) do
      options = Fluffy.Options.validate_action!(session, :clear, options)
      dispatch_driver(session, :clear, [locator, options])
    end
  end

  @doc group: "Actions"
  @doc """
  Selects local paths or in-memory `Fluffy.FilePayload` values for a file
  input, or clears its FileList with `[]`.

  One path or payload selects one file. A non-empty homogeneous list selects
  files in list order on an input with the `multiple` attribute. `[]` clears
  the current selection. The complete value is validated and snapshotted
  before the page changes. Static and LiveView drivers carry those snapshots
  into form submission or the supported managed-upload lifecycle; Playwright
  uses its native path or payload transport.

  The default aggregate selection limit is configured with
  `config :fluffy, file_input_max_bytes: 10_000_000`. Override it for one
  action with `:max_bytes`. File contents are never included in size or
  validation errors.

  Pass a chooser returned by `Fluffy.Event.file_chooser/1` directly. It targets
  its original page and preserves the session's current-page selection. Choosers
  require Playwright. The returned session keeps this action pipeable:

      pending = wait_for(session, Fluffy.Event.file_chooser())

      session
      |> click(button("Upload"))
      |> set_input_files(await(pending), "test/fixtures/homework.pdf")
      |> click(button("Save"))

  Register the wait before clicking the button. `await/1` returns the chooser;
  `set_input_files/4` fills its input and returns the session.

  ## Options

  #{NimbleOptions.docs(Fluffy.Options.file_input_schema())}
  """
  @spec set_input_files(
          Session.t(),
          Fluffy.Locator.t() | Fluffy.FileChooser.t(),
          String.t() | Fluffy.FilePayload.t() | [String.t()] | [Fluffy.FilePayload.t()],
          [file_input_option()]
        ) :: Session.t()
  def set_input_files(%Session{} = session, locator_or_chooser, selection, options \\ []) do
    as_step Step.title("set_input_files", [locator_or_chooser, selection]) do
      run_set_input_files(session, locator_or_chooser, selection, options)
    end
  end

  defp run_set_input_files(session, locator_or_chooser, selection, options) do
    options = Fluffy.Options.validate_file_input!(options)

    {max_bytes, driver_options} =
      Keyword.pop(options, :max_bytes, Keyword.fetch!(Fluffy.Options.config!(), :file_input_max_bytes))

    {source, selected_files} = SelectedFile.prepare!(selection, max_bytes)

    target_session =
      case locator_or_chooser do
        %Fluffy.FileChooser{page: page} -> Session.activate_page(session, page)
        _locator -> session
      end

    result =
      dispatch_driver(
        target_session,
        :set_input_files,
        [locator_or_chooser, source, selected_files, driver_options]
      )

    %{result | active_page: session.active_page}
  end

  @doc group: "Actions"
  @doc """
  Checks a checkbox or radio.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:check)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:check))}
  """
  @spec check(Session.t(), Fluffy.Locator.t(), [check_option()]) :: Session.t()
  def check(%Session{} = session, locator, options \\ []) do
    as_step Step.title("check", [locator]) do
      options = Fluffy.Options.validate_action!(session, :check, options)
      dispatch_driver(session, :set_checked, [locator, true, options])
    end
  end

  @doc group: "Actions"
  @doc """
  Unchecks a checkbox.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:uncheck)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:uncheck))}
  """
  @spec uncheck(Session.t(), Fluffy.Locator.t(), [uncheck_option()]) :: Session.t()
  def uncheck(%Session{} = session, locator, options \\ []) do
    as_step Step.title("uncheck", [locator]) do
      options = Fluffy.Options.validate_action!(session, :uncheck, options)
      dispatch_driver(session, :set_checked, [locator, false, options])
    end
  end

  @doc group: "Actions"
  @doc """
  Sets a checkbox or radio to `checked`, like `check/3` or `uncheck/3` chosen at runtime.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:set_checked)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:set_checked))}
  """
  @spec set_checked(Session.t(), Fluffy.Locator.t(), boolean(), [set_checked_option()]) :: Session.t()
  def set_checked(%Session{} = session, locator, checked, options \\ []) when is_boolean(checked) do
    as_step Step.title("set_checked", [locator, checked]) do
      options = Fluffy.Options.validate_action!(session, :set_checked, options)
      dispatch_driver(session, :set_checked, [locator, checked, options])
    end
  end

  @doc group: "Actions"
  @doc """
  Selects options by value or label, or explicitly with `%{value: value}`,
  `%{label: label}`, or `%{index: index}`.

  Values and labels accept `String.Chars` and are converted without HTML
  escaping. Indexes remain zero-based integers. A list requests multiple
  options; wrap a charlist in `%{value: charlist}` or `%{label: charlist}`
  to use it as one option. As in Playwright, a list is either all values and
  labels or all option maps; a mixed list raises `ArgumentError`.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:select_option)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:select_option))}
  """
  @spec select_option(Session.t(), Fluffy.Locator.t(), term(), [select_option_option()]) :: Session.t()
  def select_option(%Session{} = session, locator, requested, options \\ []) do
    as_step Step.title("select_option", [locator, requested]) do
      run_select_option(session, locator, requested, options)
    end
  end

  defp run_select_option(session, locator, requested, options) do
    options = Fluffy.Options.validate_action!(session, :select_option, options)
    requested = if is_list(requested), do: requested, else: [requested]
    requested = Enum.map(requested, &stringify_option/1)

    # Playwright types the whole list by its first element.
    if !(Enum.all?(requested, &is_binary/1) or Enum.all?(requested, &is_map/1)) do
      raise ArgumentError,
            "Fluffy.select_option/4: takes a list of values and labels or a list of option maps, not both: " <>
              inspect(requested)
    end

    dispatch_driver(session, :select_option, [locator, requested, options])
  end

  defp stringify_option(value) when is_struct(value), do: to_string(value)
  defp stringify_option(%{value: value} = option), do: %{option | value: to_string(value)}
  defp stringify_option(%{label: label} = option), do: %{option | label: to_string(label)}
  defp stringify_option(%{index: _index} = option), do: option
  defp stringify_option(value), do: to_string(value)

  @doc group: "Actions"
  @doc """
  Presses a key on one strict target. Behavior depends on the current driver.

  Playwright performs a native key press, including browser default actions,
  and accepts Playwright key names, characters, and modifier combinations.

  LiveView sends `%{"key" => key}`, with the element's values and `phx-target`
  as LiveView's client sends them, to bindings on the selected element; as
  there, a `phx-value-key` wins over the pressed key. Either or both phases may be bound, including `phx-window-keydown` and
  `phx-window-keyup` on that element. An element with no keyboard binding, or a
  disabled one, raises. Fluffy does not filter
  `phx-key`, translate key names, parse modifier combinations, synthesize input
  values, change focus, edit text, activate controls, or submit forms.
  The caller is responsible for supplying the intended key value.

  Static pages do not support `press` and raise `Fluffy.CapabilityError`.
  Use `submit/2` to submit a form explicitly on any driver.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:press)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:press))}
  """
  @spec press(Session.t(), Fluffy.Locator.t(), String.t(), [press_option()]) :: Session.t()
  def press(%Session{} = session, locator, key, options \\ []) when is_binary(key) do
    as_step Step.title("press", [locator, key]) do
      options = Fluffy.Options.validate_action!(session, :press, options)
      dispatch_driver(session, :press, [locator, key, options])
    end
  end

  @doc group: "Reads"
  @doc """
  Returns the text content of one strict target, as Playwright's `locator.textContent()`.

  It is the DOM's `textContent`: all the element's text, including hidden text and the
  content of `<script>` and `<style>`, with its whitespace as written. Upstream returns
  `nil` for a node without text content, which an element never is.

  Like every read, it waits for the target to attach, within `timeout:` (LiveView retries,
  Static checks once), and raises for a locator that matches several elements. It reads the
  value once and doesn't wait for it to change: to check a value, prefer an assertion, which
  retries ([Reading values](actions.md#reading-values)).

      name = text_content(session, by_role(:heading, level: 1))

  ## Options

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:text_content))}
  """
  @spec text_content(Session.t(), Fluffy.Locator.t(), [text_content_option()]) :: String.t() | nil
  def text_content(%Session{} = session, %Fluffy.Locator{} = locator, options \\ []) do
    as_step Step.title("text_content", [locator]) do
      options = Fluffy.Options.validate_action!(session, :text_content, options)
      dispatch_driver(session, :text_content, [locator, options])
    end
  end

  @doc group: "Reads"
  @doc """
  Returns the text content of every element the locator matches, in document order, as
  Playwright's `locator.allTextContents()`.

  As upstream, it doesn't wait for elements to match and returns `[]` if none do. It
  takes no timeout. Wait first with `assert(session, count(locator, 2))`, or check
  the texts directly with `assert(session, text(locator, ["Fluffy", "Norbert"]))`.
  """
  @spec all_text_contents(Session.t(), Fluffy.Locator.t()) :: [String.t()]
  def all_text_contents(%Session{} = session, %Fluffy.Locator{} = locator) do
    as_step Step.title("all_text_contents", [locator]) do
      dispatch_driver(session, :all_text_contents, [locator, []])
    end
  end

  @doc group: "Reads"
  @doc """
  Returns the value of the target's attribute `name`, or `nil` if it has none, as
  Playwright's `locator.getAttribute()`.

  It reads the attribute as the HTML has it, not a control's current value: use
  `input_value/3` for that. It waits and raises as `text_content/3` does.

      href = get_attribute(session, link("Hogwarts"), "href")

  ## Options

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:get_attribute))}
  """
  @spec get_attribute(Session.t(), Fluffy.Locator.t(), String.t(), [get_attribute_option()]) :: String.t() | nil
  def get_attribute(%Session{} = session, %Fluffy.Locator{} = locator, name, options \\ []) when is_binary(name) do
    as_step Step.title("get_attribute", [locator, name]) do
      options = Fluffy.Options.validate_action!(session, :get_attribute, options)
      dispatch_driver(session, :get_attribute, [locator, name, options])
    end
  end

  @doc group: "Reads"
  @doc """
  Returns the current value of an `<input>`, `<textarea>` or `<select>`, as Playwright's
  `locator.inputValue()`.

  The value is what the user sees: what `fill/4` or `select_option/4` set, or the
  control's default. A select's is its first selected option's value. A label, or an
  element inside one, reads the label's control; any other element raises. It waits and raises as
  `text_content/3` does.

      session
      |> fill(by_label("Owl"), "Hedwig")
      |> input_value(by_label("Owl"))
      #=> "Hedwig"

  ## Options

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:input_value))}
  """
  @spec input_value(Session.t(), Fluffy.Locator.t(), [input_value_option()]) :: String.t()
  def input_value(%Session{} = session, %Fluffy.Locator{} = locator, options \\ []) do
    as_step Step.title("input_value", [locator]) do
      options = Fluffy.Options.validate_action!(session, :input_value, options)
      dispatch_driver(session, :input_value, [locator, options])
    end
  end

  @doc group: "Reads"
  @doc """
  Returns one `Fluffy.Locator` per element the locator matches right now, built with
  `Fluffy.Locator.nth/2`, as Playwright's `locator.all()`.

      owls = for owl <- all(session, by_role(:listitem)), do: text_content(session, owl)

  As upstream, it doesn't wait for elements to match and returns `[]` if none do, and it
  is flaky on a list that is still changing: the elements can change between this call
  and the use of a locator. Wait first with an assertion such as `assert(session, count(locator, 2))`.
  """
  @spec all(Session.t(), Fluffy.Locator.t()) :: [Fluffy.Locator.t()]
  def all(%Session{} = session, %Fluffy.Locator{} = locator) do
    as_step Step.title("all", [locator]) do
      count = dispatch_driver(session, :all, [locator, []])
      for index <- 0..(count - 1)//1, do: Fluffy.Locator.nth(locator, index)
    end
  end

  @doc group: "Reads"
  @doc """
  Returns the HTML of the active page, its doctype and `<html>` element, as Playwright's
  `page.content()`.

  It is the document as it is now, with attributes as the page's markup and scripts left
  them; the current value of a field filled in is not an attribute, so it isn't there.
  On Static and LiveView, it is the document the driver holds: the server's HTML, with
  LiveView's renders, title updates and portals applied, but not what JavaScript changes
  in a browser, such as the classes LiveView's client adds
  ([Page content](capabilities.md#page-content)). As in Playwright, it has no timeout.

  ## Options

  Playwright-only options pass through to #{Fluffy.Options.native_reference(:content)}.

  #{NimbleOptions.docs(Fluffy.Options.action_schema(:content))}
  """
  @spec content(Session.t(), [content_option()]) :: String.t()
  def content(%Session{} = session, options \\ []) do
    as_step Step.title("content") do
      options = Fluffy.Options.validate_action!(session, :content, options)
      dispatch_driver(session, :content, [options])
    end
  end

  @doc group: "Reads"
  @doc """
  Returns the active page's title, as Playwright's `page.title()`: the text of its
  `<title>`, with whitespace collapsed, or `""` without one. On LiveView it includes
  `live_title` updates. This read takes no timeout. To wait for a title instead,
  use `assert(session, page_title("Owlery"))`.
  """
  @spec title(Session.t(), []) :: String.t()
  def title(%Session{} = session, options \\ []) do
    as_step Step.title("title") do
      Fluffy.Options.validate_untimed!(options)
      dispatch_driver(session, :title, [[]])
    end
  end

  defp dispatch_driver(session, operation, arguments), do: Backend.driver(session, operation, arguments)
end
