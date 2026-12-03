defmodule Fluffy.Conformance.NavigationAssertionTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.HTTPFixtures

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "asserts link navigation URL and content with #{driver}", %{driver: driver} do
      fixture =
        HTTPFixtures.register(fn request ->
          case request.path do
            "/start" -> %{body: html(~s(<a href="destination?source=link">Continue</a>))}
            "/destination" -> %{body: html("<h1>Arrived</h1>")}
          end
        end)

      destination = HTTPFixtures.url(fixture, "/destination?source=link")
      session = start_session(driver)

      session
      |> visit(HTTPFixtures.path(fixture, "/start"))
      |> click(by_role(:link, name: "Continue"))
      |> assert(page_url(destination))
      |> assert("Arrived" |> by_text() |> visible())
    end

    @tag driver: driver
    test "asserts form submission navigation with #{driver}", %{driver: driver} do
      fixture =
        HTTPFixtures.register(fn request ->
          case request.path do
            "/start" ->
              %{
                body:
                  html("""
                  <form action="submit" method="post">
                    <label>Query <input name="query"></label>
                    <button name="intent" value="search">Search</button>
                  </form>
                  """)
              }

            "/submit" ->
              %{body: html("<h1>Submitted</h1>")}
          end
        end)

      destination = HTTPFixtures.url(fixture, "/submit")
      session = start_session(driver)

      session
      |> visit(HTTPFixtures.path(fixture, "/start"))
      |> fill(by_label("Query"), "fluffy")
      |> click(by_role(:button, name: "Search"))
      |> assert(page_url(destination))
      |> assert("Submitted" |> by_text() |> visible())

      [request] =
        fixture
        |> HTTPFixtures.requests()
        |> Enum.filter(&(&1.path == "/submit"))

      assert request.method == "POST"
      assert request.body == "query=fluffy&intent=search"
    end

    @tag driver: driver
    test "asserts the final document after a redirect with #{driver}", %{driver: driver} do
      fixture =
        HTTPFixtures.register(fn request ->
          case request.path do
            "/start" -> %{body: html(~s(<a href="redirect">Continue</a>))}
            "/redirect" -> %{status: 302, headers: [{"location", "final"}], body: ""}
            "/final" -> %{body: html("<h1>Final</h1>")}
          end
        end)

      destination = HTTPFixtures.url(fixture, "/final")
      session = start_session(driver)

      session
      |> visit(HTTPFixtures.path(fixture, "/start"))
      |> click(by_role(:link, name: "Continue"))
      |> assert(page_url(destination))
      |> assert("Final" |> by_text() |> visible())
    end
  end

  defp html(body), do: "<!doctype html><html><body>#{body}</body></html>"

  for driver <- Drivers.backends(), redirect? <- [false, true] do
    @tag driver: driver
    test "asserts sequential navigations with #{driver}, redirect: #{redirect?}", %{
      driver: driver
    } do
      first_path = if unquote(redirect?), do: "redirect", else: "first"

      fixture =
        HTTPFixtures.register(fn request ->
          case request.path do
            "/start" -> %{body: html(~s(<a href="#{first_path}">First</a>))}
            "/redirect" -> %{status: 302, headers: [{"location", "first"}], body: ""}
            "/first" -> %{body: html(~s(<a href="second">Second</a>))}
            "/second" -> %{body: html("<h1>Second document</h1>")}
          end
        end)

      driver
      |> start_session()
      |> visit(HTTPFixtures.path(fixture, "/start"))
      |> click(by_role(:link, name: "First"))
      |> assert(page_url(HTTPFixtures.url(fixture, "/first")))
      |> assert(:link |> by_role(name: "First") |> count(0))
      |> click(by_role(:link, name: "Second"))
      |> assert(page_url(HTTPFixtures.url(fixture, "/second")))
      |> assert(:heading |> by_role(name: "Second document") |> visible())
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "asserts a fragment navigation before a new document with #{driver}", %{driver: driver} do
      fixture =
        HTTPFixtures.register(fn request ->
          case request.path do
            "/start" ->
              %{
                body:
                  html(~s(<a href="#section">Section</a><a href="second">Second</a><p id="section">Section content</p>))
              }

            "/second" ->
              %{body: html("<h1>Second document</h1>")}
          end
        end)

      driver
      |> start_session()
      |> visit(HTTPFixtures.path(fixture, "/start"))
      |> click(by_role(:link, name: "Section", exact: true))
      |> assert(page_url(HTTPFixtures.url(fixture, "/start#section")))
      |> assert("Section content" |> by_text() |> visible())
      |> click(by_role(:link, name: "Second"))
      |> assert(page_url(HTTPFixtures.url(fixture, "/second")))
      |> assert(:heading |> by_role(name: "Second document") |> visible())
    end
  end

  for driver <- Drivers.backends(), kind <- [:patch, :navigate] do
    @tag driver: driver
    test "asserts a LiveView #{kind} before another navigation with #{driver}", %{driver: driver} do
      {link, destination, content} =
        case unquote(kind) do
          :patch -> {"Reveal passage", "/live/chamber-map?step=patched", "Map position: patched"}
          :navigate -> {"Secret chamber", "/live/secret-chamber", "The secret chamber is open"}
        end

      driver
      |> start_session()
      |> visit("/live/chamber-map")
      |> click(by_role(:link, name: link, exact: true))
      |> assert(page_url(destination))
      |> assert(content |> by_text(exact: true) |> visible())
      |> visit("/chamber")
      |> assert(page_url("/chamber"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "asserts a same-URL reload before another navigation with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/chamber")
      |> reload()
      |> assert(page_url("/chamber"))
      |> assert("The guardian sleeps" |> by_text() |> visible())
      |> visit("/live/chamber-map")
      |> assert(page_url("/live/chamber-map"))
    end

    @tag driver: driver
    test "keeps the URL after a LiveView patch to the current URL with #{driver}", %{driver: driver} do
      session = driver |> start_session() |> visit("/live/chamber-map?step=patched")

      session
      |> click(by_role(:link, name: "Reveal passage", exact: true))
      |> assert(page_url("/live/chamber-map?step=patched"))
    end
  end
end
