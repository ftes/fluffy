defmodule Fluffy.Conformance.ClientNavigationReadinessTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator
  import Fluffy.Playwright

  alias Fluffy.Support.HTTPFixtures

  for {operation, button} <- [assign: "Assign ready", replace: "Replace ready"] do
    @tag driver: :playwright
    test "adopts a LiveView reached by client-side #{operation}" do
      topic = "client-#{unquote(operation)}-#{System.unique_integer([:positive])}"
      message = "#{unquote(operation)} connected"
      destination = "/live/redirect-ready?topic=#{topic}"

      session =
        :playwright
        |> start_session()
        |> visit("/actions/client-navigation?topic=#{topic}")
        |> click(by_role(:button, name: unquote(button)))
        |> assert(page_url(destination))

      :ok = Phoenix.PubSub.broadcast(Fluffy.TestPubSub, topic, {:redirect_ready, message})

      assert(session, "Broadcast: #{message}" |> by_text(exact: true) |> visible())
    end
  end

  @tag driver: :playwright
  test "adopts a document-level client-side history traversal" do
    :playwright
    |> start_session()
    |> visit("/actions/history-source")
    |> click(by_role(:button, name: "Open secret passage"))
    |> assert(page_url("/actions/history-target"))
    |> click(by_role(:button, name: "Back to chamber entrance"))
    |> assert(page_url("/actions/history-source"))
    |> assert(:button |> by_role(name: "Open secret passage") |> visible())
  end

  @tag driver: :playwright
  test "keeps a client-side history state change out of document adoption" do
    :playwright
    |> start_session()
    |> visit("/actions/history-push-state")
    |> click(by_role(:button, name: "Reveal secret passage"))
    |> assert(page_url("/actions/history-push-state?step=pushed"))
  end

  @tag driver: :playwright
  test "a same-URL reload adopts the new document" do
    counter = start_supervised!({Agent, fn -> 0 end})

    fixture =
      HTTPFixtures.register(fn _request ->
        attempt = Agent.get_and_update(counter, &{&1 + 1, &1 + 1})
        %{body: ~s|<p>Attempt #{attempt}</p><button onclick="location.reload()">Reload</button>|}
      end)

    session =
      :playwright
      |> start_session()
      |> visit(HTTPFixtures.path(fixture))

    first = current_page(session)
    assert(session, "Attempt 1" |> by_text(exact: true) |> visible())
    initial_url = Fluffy.Page.url(first)
    session = click(session, by_role(:button, name: "Reload"))
    reloaded = current_page(session)
    assert reloaded == first
    assert Fluffy.Page.url(first) == initial_url
    assert(session, "Attempt 2" |> by_text(exact: true) |> visible())
  end

  @tag driver: :playwright
  test "an action follows documents that navigate on load" do
    # Each hop replaces the execution context of Fluffy's post-action check.
    fixture =
      HTTPFixtures.register(fn request ->
        case request.path do
          "/start" -> %{body: ~s|<button onclick="location.assign('hop-1')">Enter</button>|}
          "/hop-1" -> %{body: ~s|<script>location.replace('hop-2')</script>|}
          "/hop-2" -> %{body: ~s|<script>location.replace('hop-3')</script>|}
          "/hop-3" -> %{body: ~s|<script>location.replace('arrived')</script>|}
          "/arrived" -> %{body: "<p>Arrived</p>"}
        end
      end)

    :playwright
    |> start_session()
    |> visit(HTTPFixtures.path(fixture, "/start"))
    |> click(by_role(:button, name: "Enter"))
    |> assert(page_url(HTTPFixtures.path(fixture, "/arrived")))
    |> assert("Arrived" |> by_text(exact: true) |> visible())
  end

  @tag driver: :playwright
  test "a requestless document is adopted" do
    fixture = HTTPFixtures.register(%{body: ~s(<a href="about:blank">Blank</a>)})

    session =
      :playwright
      |> start_session()
      |> visit(HTTPFixtures.path(fixture))
      |> click(by_role(:link, name: "Blank"))

    assert Fluffy.Page.url(current_page(session)) == "about:blank"
    assert(session, :link |> by_role(name: "Blank") |> count(0))
  end
end
