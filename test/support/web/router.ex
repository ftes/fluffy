defmodule Fluffy.Support.Web.Router do
  @moduledoc false

  use Phoenix.Router

  import Phoenix.LiveView.Router
  import Plug.BasicAuth, only: [basic_auth: 2]

  alias Fluffy.Support.Web
  alias Fluffy.Support.Web.Layouts

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_live_flash)
    plug(:put_root_layout, html: {Layouts, :root})
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)
  end

  pipeline :kennel do
    plug(:put_root_layout, html: {Layouts, :kennel})
  end

  pipeline :initial_connection_authorization do
    plug(Fluffy.Support.Web.InitialConnectionAuthorization)
  end

  pipeline :hagrids_basic_auth do
    plug(:basic_auth, username: "hagrid", password: "fluffy")
  end

  scope "/", Web do
    get("/health", PageController, :health)
    get("/harness", PageController, :harness)
    get("/stage", PageController, :harness)
    get("/chamber", PageController, :static)
    get("/notice-board", PageController, :notice_board)
    get("/actions/click", PageController, :click_source)
    get("/actions/live", PageController, :live_source)
    get("/actions/client-navigation", PageController, :client_navigation)
    get("/actions/history-source", PageController, :history_source)
    get("/actions/history-target", PageController, :history_target)
    get("/actions/history-push-state", PageController, :history_push_state)
    get("/actions/disconnected-live-root", PageController, :disconnected_live_root)
    get("/redirect/live-ready", PageController, :redirect_live_ready)
    get("/redirect/loop", PageController, :redirect_loop)
    get("/redirect/prophet", PageController, :prophet)
  end

  scope "/live", Web do
    pipe_through(:browser)

    post("/trigger-on-connect/hand-off", PageController, :session_hand_off)

    live_session :fluffy_sandbox, on_mount: Fluffy.Sandbox do
      live("/three-heads", CounterLive)
      live("/fluffy", SmokeLive)
      live("/async", AsyncLive)
      live("/chamber-map", NavigationLive)
      live("/secret-chamber", DestinationLive)
      live("/mounted-patch", MountedPatchLive)
      live("/session", SessionLive)
      live("/database", DatabaseLive)
      live("/howler", HowlerLive)
      live("/potions", FormLive)
      live("/trigger-on-connect", TriggerOnConnectLive)
      live("/trigger-on-connect/patched", TriggerOnConnectLive)
      live("/file-navigation", FileNavigationLive)
      live("/scrolls", LiveUploadLive)
      live("/scrolls/:mode", LiveUploadLive)
      live("/mystic-creatures", ActionabilityLive)
      live("/action-retries", ActionRetryLive)
      live("/timing", TimingLive)
      live("/redirect-ready", RedirectReadyLive)
      live("/phoenix-html-link", PhoenixHTMLLinkLive)
      live("/nested", NestedParentLive)
      live("/enchanted-title", PageTitleLive)
      live("/keyboard", KeyboardLive)
      live("/patching/:mode", PatchingLive)
      live("/checked-controls", CheckedControlsLive)
      live("/role-states", RoleStatesLive)
      live("/radio-shift", RadioShiftLive)
      live("/click-checkable", ClickCheckableLive)
      live("/click-bindings", ClickBindingsLive)
      live("/label-clicks", LabelClickLive)
      live("/unchecked-controls", UncheckedControlsLive)
      live("/shifted-controls", ShiftedControlsLive)
      live("/patched-controls", PatchedControlsLive)
      live("/patched-checks", PatchedChecksLive)
      live("/used-shift", UsedShiftLive)
      live("/submit-used", SubmitUsedLive)
      live("/enrolment", EnrolmentLive)
      live("/no-content", NoContentLive)
      live("/clock", ClockLive)
      live("/expectations", ExpectationsLive)
      live("/owlery", OwleryLive)
      live("/locator-fixtures/:markup", LocatorFixturesLive)
      live("/lumos", LumosLive)
      live("/notice-board", NoticeBoardLive)
    end

    live_session :fluffy_own_sandbox_hook, on_mount: Web.OwnSandboxHook do
      live("/lumos-own-hook", LumosLive)
    end
  end

  scope "/live", Web do
    pipe_through([:browser, :kennel])

    live_session :fluffy_kennel, on_mount: Fluffy.Sandbox do
      live("/kennel", KennelLive)
      live("/kennel/kitchen", KennelKitchenLive)
    end
  end

  scope "/session", Web do
    pipe_through(:browser)

    get("/start", PageController, :session_start)
    get("/show", PageController, :session_show)
    post("/hand-off", PageController, :session_hand_off)
    post("/marauders-map", PageController, :marauders_map)
    post("/enrol", PageController, :enrol)
  end

  scope "/initial-connection", Web do
    pipe_through([:browser, :initial_connection_authorization])

    get("/chamber", PageController, :initial_connection_static)
  end

  scope "/initial-connection", Web do
    pipe_through(:browser)

    get("/redirect", PageController, :initial_connection_redirect)
    get("/redirected", PageController, :initial_connection_redirected)
  end

  scope "/live", Web do
    pipe_through([:browser, :initial_connection_authorization])

    live_session :fluffy_initial_connection, on_mount: Fluffy.Sandbox do
      live("/initial-connection", InitialConnectionLive)
    end
  end

  scope "/live", Web do
    pipe_through([:browser, :hagrids_basic_auth])

    live_session :fluffy_trapdoor, on_mount: Fluffy.Sandbox do
      live("/trapdoor", TrapdoorLive)
    end
  end

  scope "/", Web do
    pipe_through(:browser)

    get("/embedded-ready", PageController, :embedded_ready)
    get("/unrouted-live", PageController, :unrouted_live)
    get("/database", PageController, :database)
    get("/databases", PageController, :databases)
    get("/burnt-howler", PageController, :burnt_howler)
  end
end
