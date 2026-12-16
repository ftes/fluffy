defmodule Fluffy.Conformance.LiveFormTest do
  use Fluffy.Support.Case, async: false
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator
  import Fluffy.Playwright

  alias Fluffy.Support.HTTPFixtures
  alias Fluffy.Support.Server

  test "Live reset buttons do not reset fields and still dispatch server events" do
    session = :phoenix |> start_session() |> visit("/live/potions")

    session
    |> fill(by_label("Reset name"), "changed")
    |> uncheck(by_label("Reset choice"))
    |> click(by_role(:button, name: "Native reset", exact: true))
    |> assert(value(by_label("Reset name"), "changed"))
    |> refute(checked(by_label("Reset choice")))
    |> click(by_role(:button, name: "Reset with server event", exact: true))
    |> assert("#drafts > div:first-child input" |> by_css() |> value("B"))
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "String.Chars values reach LiveView change events as literal strings with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> fill(by_label("First ingredient"), ~D[2026-09-30])
      |> assert("Last first: 2026-09-30" |> by_text() |> visible())
      |> fill(by_label("Final ingredient"), %Fluffy.Support.FormValue{value: "<tag>&"})
      |> assert("Last last: custom:<tag>&" |> by_text() |> visible())
      |> select_option(by_label("Potion colours"), [%{value: :blue}, %{value: :green}])
      |> assert("Potion colours" |> by_label() |> values(["green", "blue"]))
    end

    @tag driver: driver
    test "unchanged sticky LiveView renders preserve entered form values with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions?sticky=true")
      |> fill(by_label("Uncontrolled email"), "hermione@hogwarts.example")
      |> fill(by_label("Uncontrolled name"), "Hermione")
      |> assert("Uncontrolled email" |> by_label() |> value("hermione@hogwarts.example"))
      |> assert("Uncontrolled name" |> by_label() |> value("Hermione"))
    end

    @tag driver: driver
    test "Live changes use current properties and latest server DOM with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      first = by_label("First ingredient")
      last = by_label("Final ingredient")
      stubborn = by_label("Cauldron controlled")

      session
      |> visit("/live/potions")
      |> fill(first, "moonstone")
      |> assert(value(first, "moonstone"))
      |> assert("#hidden-version" |> by_css() |> value("version-2"))
      |> assert("Last target: wizard/first" |> by_text() |> visible())
      |> assert("Unused first: false" |> by_text() |> visible())
      |> assert("Unused last: true" |> by_text() |> visible())
      |> fill(last, "phoenix feather")
      |> assert(value(last, "phoenix feather"))
      |> assert("#hidden-version" |> by_css() |> value("version-3"))
      |> assert("Last target: wizard/last" |> by_text() |> visible())
      |> assert("Unused first: false" |> by_text() |> visible())
      |> assert("Unused last: false" |> by_text() |> visible())
      |> fill(stubborn, "silver dust")
      |> assert(value(stubborn, if(driver == :playwright, do: "silver dust", else: "server-4")))
      |> fill(last, "dragon scale")
      |> assert(value(stubborn, "server-5"))
      |> assert("Last first: moonstone" |> by_text() |> visible())
      |> assert("Last last: dragon scale" |> by_text() |> visible())
      |> assert("Last version: version-4" |> by_text() |> visible())
    end

    @tag driver: driver
    test "checking a radio marks only that radio used, even after a patch shifts its group with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/used-shift")
      |> click(by_role(:radio, name: "c"))
      |> assert("Changed: true" |> by_text() |> visible())
      |> fill(by_label("Other"), "x")
      |> assert("key:other" |> by_text(exact: true) |> visible())
      |> assert("key:_unused_note" |> by_text(exact: true) |> visible())
      |> assert("key:_unused_choice" |> by_text(exact: true) |> count(0))
    end

    @tag driver: driver
    test "the inserted note inherits the first radio's used state with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/used-shift")
      |> click(by_role(:radio, name: "a"))
      |> assert("Changed: true" |> by_text() |> visible())
      |> click(by_role(:radio, name: "b"))
      |> assert(text(by_css("li"), ~w(key:_unused_other key:choice key:note key:other)))
      |> fill(by_label("Other"), "owl")
      |> assert(text(by_css("li"), ~w(key:note key:other)))
    end

    @tag driver: driver
    test "a new input at the end of the shifted form starts unused with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/used-shift")
      |> fill(by_label("Other"), "owl")
      |> assert("Changed: true" |> by_text() |> visible())
      |> click(by_role(:radio, name: "c"))
      |> assert(text(by_css("li"), ~w(key:_unused_note key:_unused_other key:choice key:note key:other)))
    end

    @tag driver: driver
    test "a submit marks every form control used for later changes with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/submit-used")
      |> fill(by_label("Name"), "Hermione")
      |> assert("Email is required" |> by_text() |> count(0))
      |> click(by_role(:button, name: "Save"))
      |> assert("Submits: 1" |> by_text() |> visible())
      |> assert("Email is required" |> by_text() |> visible())
      |> fill(by_label("Name"), "Hermione Granger")
      |> assert(value(by_label("Name"), "Hermione Granger"))
      |> assert("Email is required" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a submit blocked by an upload entry error still marks the form used with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/submit-used?upload=oversized")
      |> fill(by_label("Name"), "Hermione")
      |> set_input_files(by_label("Attachment"), Path.expand("../support/fixtures/fluffy-upload.txt", __DIR__))
      |> assert("Upload errors: 1" |> by_text() |> visible())
      |> click(by_role(:button, name: "Save"))
      |> assert("Submits: 0" |> by_text() |> visible())
      |> fill(by_label("Name"), "Hermione Granger")
      |> assert(value(by_label("Name"), "Hermione Granger"))
      |> assert("Email is required" |> by_text() |> visible())
    end

    # The form also has an HTTP action, which a cancelled submit never reaches.
    @tag driver: driver
    test "submit sends a phx-submit form to LiveView only with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> fill(by_label("Row 0"), "aconite")
      |> submit(by_css("#wizard-form"), timeout: 2_000)
      |> assert("Saved rows: aconite, belladonna, cinder" |> by_text() |> visible())
      |> assert(page_url(&(&1.path == "/live/potions")))
    end

    for status <- [204, 205] do
      @tag driver: driver
      # LiveView's client disconnects as the form submits, so the kept page stays inert.
      test "a #{status} response to an HTTP form keeps the disconnected LiveView page with #{driver}", %{
        driver: driver
      } do
        fixture = HTTPFixtures.register(%{status: unquote(status)})

        driver
        |> start_session()
        |> visit("/live/no-content?" <> URI.encode_query(to: HTTPFixtures.path(fixture, "/save")))
        |> click(by_role(:button, name: "Increment"))
        |> assert("Count: 1" |> by_text() |> visible())
        |> fill(by_label("Note"), "edited")
        |> submit(by_css("#http-form"), timeout: 2_000)
        |> assert("Note" |> by_label() |> value("edited"))
        |> assert(page_url(&(&1.path == "/live/no-content")))
        |> click(by_role(:button, name: "Increment"))
        |> assert("Count: 1" |> by_text() |> visible())

        assert [%{method: "POST", body: "note=edited"}] = HTTPFixtures.requests(fixture)
      end
    end

    @tag driver: driver
    test "Live submission serializes the final dynamic DOM with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session =
        session
        |> visit("/live/potions")
        |> fill(by_label("Row 0"), "aconite")
        |> fill(by_label("Row 1"), "bezoar")
        |> fill(by_label("Row 2"), "cinder")
        |> click(by_role(:button, name: "Remove row 1"))
        |> assert("Row 1" |> by_label() |> count(0))
        |> click(by_role(:button, name: "Bottle potion", exact: true))

      session
      |> assert("Saved rows: aconite, cinder" |> by_text() |> visible())
      |> assert("Saved drop is only empty: true" |> by_text() |> visible())
      |> assert("Saved external: outside" |> by_text() |> visible())
      |> assert("Saved commit: save" |> by_text() |> visible())
    end

    @tag driver: driver
    test "Live check and select state round-trips through patches with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      enabled = by_role(:checkbox, name: "Enabled")
      colours = by_label("Potion colours")

      session
      |> visit("/live/potions")
      |> check(enabled)
      |> assert(checked(enabled))
      |> select_option(colours, ["blue", "green"])
      |> assert(values(colours, ["green", "blue"]))
      |> uncheck(enabled)
      |> refute(checked(enabled))
    end

    @tag driver: driver
    test "Live check dispatches phx-click only when checkedness changes with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)
      checkbox = by_role(:checkbox, name: "Enabled")

      session
      |> visit("/live/potions")
      |> check(checkbox)
      |> assert("Checkbox clicks: 1" |> by_text() |> visible())
      |> assert("Event targets: wizard/enabled" |> by_text() |> visible())
      |> check(checkbox)
      |> assert("Checkbox clicks: 1" |> by_text() |> visible())
      |> uncheck(checkbox)
      |> assert("Checkbox clicks: 2" |> by_text() |> visible())
      |> assert("Event targets: wizard/enabled, wizard/enabled" |> by_text() |> visible())
    end

    @tag driver: driver
    test "Live submission uses controls added and renamed after editing with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> fill(by_label("First ingredient"), "moonstone")
      |> click(by_role(:button, name: "Change recipe and add ingredient"))
      |> assert("First ingredient" |> by_label() |> value("moonstone"))
      |> click(by_role(:button, name: "Bottle potion", exact: true))
      |> assert("Saved dynamic controls: true" |> by_text() |> visible())
    end

    @tag driver: driver
    test "Live keyed reorder and replacement reset the unfocused input with #{driver}", %{driver: driver} do
      draft = by_label("Potion draft A")

      driver
      |> start_session()
      |> visit("/live/potions")
      |> fill(draft, "client draft")
      |> click(by_role(:button, name: "Reorder potion drafts"))
      |> assert("#drafts > div:first-child input" |> by_css() |> value("B"))
      |> assert(value(draft, "A"))
      |> fill(draft, "client draft")
      |> click(by_role(:button, name: "Replace potion draft A"))
      |> assert(value(draft, "A"))
    end

    @tag driver: driver
    test "keyed reorder preserves text only with browser focus using #{driver}", %{driver: driver} do
      draft = by_label("Potion draft A")

      driver
      |> start_session()
      |> visit("/live/potions")
      |> fill(draft, "client draft")
      |> press(draft, "Enter")
      |> assert("#drafts > div:first-child input" |> by_css() |> value("B"))
      |> assert(value(draft, if(driver == :playwright, do: "client draft", else: "A")))
    end

    @tag driver: driver
    test "Live patches reset an unfocused input with an unchanged server default with #{driver}", %{
      driver: driver
    } do
      draft = by_label("Potion draft A")

      driver
      |> start_session()
      |> visit("/live/potions")
      |> fill(draft, "client draft")
      |> click(by_role(:button, name: "Disable first ingredient"))
      |> assert("First ingredient" |> by_label() |> disabled())
      |> assert(value(draft, "A"))
    end

    @tag driver: driver
    test "an input-level phx-change sends only that control with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> fill(by_label("Direct"), "only me")
      |> assert("Input event direct: only me" |> by_text() |> visible())
      |> assert("Input event has first: false" |> by_text() |> visible())
      |> assert("Input event target: wizard/direct" |> by_text() |> visible())
    end

    @tag driver: driver
    test "Live target paths use query-decoded input names with #{driver}", %{driver: driver} do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> fill(by_label("Encoded target"), "value")
      |> assert("Last target: wizard/target key" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a control disabled after editing is omitted from Live submission with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> fill(by_label("First ingredient"), "moonstone")
      |> click(by_role(:button, name: "Disable first ingredient"))
      |> click(by_role(:button, name: "Bottle potion", exact: true))
      |> assert("Saved first present: false" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a Live submitter can navigate and retains its identity with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Bottle and enter chamber"))
      |> assert("The secret chamber is open" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/live/secret-chamber"))
    end

    @tag driver: driver
    test "a normal form submission leaves LiveView through the session backend with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Leave potion lab"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=live-form"))
    end

    @tag driver: driver
    test "phx-trigger-action hands the final form to HTTP navigation with #{driver}", %{
      driver: driver
    } do
      session = start_session(driver)

      session
      |> visit("/live/potions")
      |> fill(by_label("Cauldron controlled"), "silver dust")
      |> click(by_role(:button, name: "Send potion over HTTP"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(
        page_url(fn url ->
          URI.decode_query(url.query)["wizard[stubborn]"] ==
            if(driver == :playwright, do: "silver dust", else: "server-2")
        end)
      )
    end

    @tag driver: driver
    test "phx-trigger-action posts typed values its render drops, and a changed hidden one, with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/enrolment")
      |> fill(by_label("Owl post"), "Harry@Hogwarts.example")
      |> fill(by_label("Password"), "alohomora")
      |> fill(by_label("Motto"), "Mischief managed")
      |> click(by_role(:button, name: "Enrol at Hogwarts"))
      |> assert("Enrolled harry@hogwarts.example" |> by_text(exact: true) |> visible())
      |> assert("Password: alohomora" |> by_text() |> visible())
      |> assert("Motto: Mischief managed" |> by_text() |> visible())
    end

    @tag driver: driver
    test "an unrelated Live action can trigger an external form with #{driver}", %{
      driver: driver
    } do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Trigger from elsewhere", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=external-trigger"))
    end

    @tag driver: driver
    test "phx-trigger-action is committed after a Live patch with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Patch and trigger", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=external-trigger"))
    end

    @tag driver: driver
    test "a server redirect wins over phx-trigger-action with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Redirect and trigger", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=trigger-redirect"))
    end

    @tag driver: driver
    test "a Live navigation wins over phx-trigger-action with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Navigate and trigger", exact: true))
      |> assert("The secret chamber is open" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/live/secret-chamber"))
    end

    @tag driver: driver
    test "the last simultaneously triggered form wins with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Trigger multiple", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=second-trigger"))
    end

    @tag driver: driver
    test "a dynamically inserted triggered form is submitted with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/potions")
      |> click(by_role(:button, name: "Show trigger form", exact: true))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> assert(page_url(Server.base_url() <> "/chamber?from=dynamic-trigger"))
    end

    @tag driver: driver
    test "a form triggered on the connected render is submitted with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/trigger-on-connect?identity=hermione")
      |> assert(page_url(Server.base_url() <> "/session/show"))
      |> assert("Static identity: hermione" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a form triggered on the connected render beats a navigation sent after the join with #{driver}",
         %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/trigger-on-connect?identity=hermione&then=navigate")
      |> assert(page_url(Server.base_url() <> "/session/show"))
      |> assert("Static identity: hermione" |> by_text() |> visible())
    end

    @tag driver: driver
    test "a form triggered on the connected render can leave for another origin with #{driver}", %{driver: driver} do
      session = start_session(driver)

      # A browser really loads the external page, so Playwright stubs its host.
      if driver == :playwright do
        Fluffy.Playwright.route(session, "https://ministry.example/**", fn route ->
          Playwright.Route.fulfill!(route, content_type: "text/html", body: "<h1>Floo to the Ministry</h1>")
        end)
      end

      session
      |> visit("/live/trigger-on-connect?identity=hermione&trigger=ministry")
      |> assert(page_url("https://ministry.example/floo"))
    end

    @tag driver: driver
    test "a form triggered on the dead render only is not submitted with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/trigger-on-connect?identity=hermione&trigger=dead")
      |> assert("Floo powder for hermione" |> by_text() |> visible())
      # The LiveView client disconnects before it submits a triggered form, so
      # the view only answers if it was not submitted.
      |> click(by_role(:button, name: "Lumos"))
      |> assert("Wand lit" |> by_text() |> visible())
      |> assert(page_url(~r|/live/trigger-on-connect\?|))
    end

    # An action waits for its target through the form's navigation.
    @tag driver: driver
    test "a form triggered from handle_info is submitted with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/trigger-on-connect?identity=hermione&trigger=later")
      |> click(by_role(:button, name: "Trigger later"))
      |> click(by_text("Static identity: hermione"))
      |> assert(page_url(Server.base_url() <> "/session/show"))
    end

    # The form's relative action resolves from the patched URL.
    @tag driver: driver
    test "a form triggered in handle_params after a server push_patch is submitted with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/trigger-on-connect?identity=hermione&trigger=later&form=relative")
      |> click(by_role(:button, name: "Patch later"))
      |> assert(page_url(Server.base_url() <> "/session/show"))
      |> assert("Static identity: hermione" |> by_text() |> visible())
    end

    # LiveView's client unloads before it submits a triggered form, so a
    # download leaves an inert page that does not submit the form again.
    @tag driver: driver
    test "a triggered form that downloads leaves the page inert with #{driver}", %{driver: driver} do
      session = start_session(driver)
      pending = wait_for(session, Fluffy.Event.download())

      session =
        session
        |> visit("/live/trigger-on-connect?identity=hermione&trigger=later&form=map")
        |> click(by_role(:button, name: "Trigger later"))
        # Phoenix reads the pushed render as the expectation waits for it.
        |> assert("I solemnly swear that I am up to no good" |> by_text() |> visible())

      download = await(pending)
      assert download.suggested_filename == "marauders_map.csv"
      assert Fluffy.Download.read(download) == "student\nhermione\n"

      session = assert(session, "Floo powder for hermione" |> by_text() |> visible())

      if driver == :phoenix do
        session
        |> click(by_role(:button, name: "Lumos"))
        |> assert("Wand lit" |> by_text() |> count(0))
      end
    end
  end

  test "a form triggered on every connected render fails at the redirect limit" do
    session = start_session(:phoenix)

    assert_raise Fluffy.OperationError, ~r/exceeded 20 redirects/, fn ->
      visit(session, "/live/trigger-on-connect?trigger=loop")
    end
  end

  # In a browser the form is already submitted, whatever the test's timeout.
  test "an expectation without timeout budget follows a form the view triggered" do
    session = :phoenix |> start_session() |> visit("/live/trigger-on-connect?identity=hermione&trigger=later")
    view = Fluffy.Session.page_state(session).view.pid
    send(view, :trigger)
    # Returns once the view handled the message.
    :sys.get_state(view)

    assert(session, page_url(Server.base_url() <> "/session/show"), timeout: :once)
  end

  test "the Phoenix driver eagerly synchronizes a blur-debounced form mutation" do
    debounced = by_label("Debounced", exact: true)

    :phoenix
    |> start_session()
    |> visit("/live/potions")
    |> fill(debounced, "sent by fill")
    |> assert("Last debounced: sent by fill" |> by_text() |> visible())
    |> assert("Event targets: wizard/debounced" |> by_text(exact: true) |> visible())
  end

  test "the Phoenix driver eagerly synchronizes a numeric-debounced form mutation" do
    :phoenix
    |> start_session()
    |> visit("/live/potions")
    |> fill(by_label("Timed", exact: true), "sent by fill")
    |> assert("Last target: wizard/timed" |> by_text() |> visible(), timeout: :once)
    |> assert("Event targets: wizard/timed" |> by_text() |> visible(), timeout: :once)
  end

  @tag driver: :playwright
  test "Playwright preserves blur-only LiveView change delivery" do
    debounced = by_label("Debounced", exact: true)

    :playwright
    |> start_session()
    |> visit("/live/potions")
    |> fill(debounced, "sent on blur")
    |> assert("Last debounced: none" |> by_text(exact: true) |> visible(), timeout: :once)
    |> blur(debounced)
    |> assert("Last debounced: sent on blur" |> by_text(exact: true) |> visible())
  end

  test "the Live driver rejects browser-owned indeterminate checkbox state" do
    session = :phoenix |> start_session() |> visit("/live/potions")

    error =
      assert_raise Fluffy.CapabilityError, fn ->
        assert(
          session,
          :checkbox |> by_role(name: "Enabled") |> checked(indeterminate: true)
        )
      end

    assert error.capability == :indeterminate_checked_state
    assert error.driver == :live
  end
end
