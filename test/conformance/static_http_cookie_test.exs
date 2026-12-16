defmodule Fluffy.Conformance.StaticHTTPCookieTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  alias Fluffy.Support.HTTPFixtures

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "updates same-name cookies between POST redirects with #{driver}", %{driver: driver} do
      fixture =
        HTTPFixtures.register_sequence([
          %{body: ~s(<form method="post" action="send"><button name="owl" value="hedwig">Send</button></form>)},
          %{
            status: 307,
            headers: [
              {"location", "relay?hop=1"},
              {"set-cookie", "post=ordinary; Path=/"},
              {"set-cookie", "post=express"}
            ]
          },
          %{
            status: 303,
            headers: [
              {"location", "../receipt?hop=2"},
              {"set-cookie", "post=delivered; Path=/"},
              {"set-cookie", "post=; Max-Age=0"}
            ]
          },
          %{body: html()},
          %{body: html()}
        ])

      session = start_session(driver)

      session
      |> visit(HTTPFixtures.path(fixture, "/owlery/start"))
      |> click(by_role(:button, name: "Send"))
      |> assert(page_url(HTTPFixtures.url(fixture, "/receipt?hop=2")))
      |> visit(HTTPFixtures.path(fixture, "/owlery/read"))

      assert Enum.map(HTTPFixtures.requests(fixture), fn request ->
               {request.method, request.path, request.query, request.body, cookie_header(request)}
             end) == [
               {"GET", "/owlery/start", "", "", ""},
               {"POST", "/owlery/send", "", "owl=hedwig", ""},
               {"POST", "/owlery/relay", "hop=1", "owl=hedwig", "post=express; post=ordinary"},
               {"GET", "/receipt", "hop=2", "", "post=delivered"},
               {"GET", "/owlery/read", "", "", "post=delivered"}
             ]

      assert [%{name: "post", value: "delivered", path: "/"}] = cookies(session)
    end

    for attribute <- ["Domain", "Max-Age"] do
      @tag driver: driver
      test "handles a bare #{attribute} cookie attribute with #{driver}", %{driver: driver} do
        fixture =
          HTTPFixtures.register_sequence([
            %{headers: [{"set-cookie", "owl=hedwig; #{unquote(attribute)}; Path=/"}], body: html()},
            %{body: html()}
          ])

        driver
        |> start_session()
        |> visit(HTTPFixtures.path(fixture, "/set"))
        |> visit(HTTPFixtures.path(fixture, "/read"))

        [_set, read] = HTTPFixtures.requests(fixture)
        # WebKit on macOS drops the whole cookie for a bare Max-Age.
        if unquote(attribute) == "Max-Age" and driver == :playwright and playwright_engine?(:webkit) and
             :os.type() == {:unix, :darwin} do
          assert cookie_header(read) == ""
        else
          assert cookie_header(read) == "owl=hedwig"
        end
      end
    end

    @tag driver: driver
    test "creates, scopes, replaces, and deletes cookies with #{driver}", %{driver: driver} do
      fixture = HTTPFixtures.register(&cookie_response/1)
      session = start_session(driver)

      visit(session, HTTPFixtures.path(fixture, "/account/set"))
      visit(session, HTTPFixtures.path(fixture, "/outside"))
      visit(session, HTTPFixtures.path(fixture, "/account/read"))
      visit(session, HTTPFixtures.path(fixture, "/replace"))
      visit(session, HTTPFixtures.path(fixture, "/read-replacement"))
      visit(session, HTTPFixtures.path(fixture, "/delete"))
      visit(session, HTTPFixtures.path(fixture, "/after-delete"))

      assert(session, "Cookie observation" |> by_text() |> visible())

      [_set, outside, account, replace, replaced, delete, deleted] =
        HTTPFixtures.requests(fixture)

      assert cookie_map(outside) == %{"root" => "one", "theme" => "light"}

      assert cookie_map(account) == %{
               "account" => "inside",
               "root" => "one",
               "theme" => "light"
             }

      assert cookie_map(replace)["theme"] == "light"
      assert cookie_map(replaced)["theme"] == "dark"
      assert cookie_map(delete)["theme"] == "dark"
      refute Map.has_key?(cookie_map(deleted), "theme")
      assert cookie_map(deleted)["root"] == "one"
    end

    @tag driver: driver
    test "isolates cookies between independent #{driver} sessions", %{driver: driver} do
      fixture =
        HTTPFixtures.register(fn request ->
          case request.path do
            "/set" ->
              %{headers: [{"set-cookie", "secret=alpha; Path=/"}], body: html()}

            "/read" ->
              %{body: html()}
          end
        end)

      first = start_session(driver)
      second = start_session(driver)

      visit(first, HTTPFixtures.path(fixture, "/set"))
      _second = visit(second, HTTPFixtures.path(fixture, "/read"))
      visit(first, HTTPFixtures.path(fixture, "/read"))

      [_set, second_read, first_read] = HTTPFixtures.requests(fixture)
      assert cookie_map(second_read) == %{}
      assert cookie_map(first_read) == %{"secret" => "alpha"}
    end

    @tag driver: driver
    if driver == :playwright, do: @tag(:webkit_difference)

    test "sends Secure cookies to the trustworthy loopback origin with #{driver}", %{
      driver: driver
    } do
      fixture =
        HTTPFixtures.register(fn request ->
          headers =
            if request.path == "/set",
              do: [{"set-cookie", "secure_session=present; Path=/; Secure; HttpOnly"}],
              else: []

          %{headers: headers, body: html()}
        end)

      session = start_session(driver)

      _session =
        session
        |> visit(HTTPFixtures.path(fixture, "/set"))
        |> visit(HTTPFixtures.path(fixture, "/read"))

      [_set, read] = HTTPFixtures.requests(fixture)

      if sends_secure_loopback_cookies?(driver),
        do: assert(cookie_map(read)["secure_session"] == "present"),
        else: refute(Map.has_key?(cookie_map(read), "secure_session"))
    end
  end

  # WebKit does not treat http loopback as trustworthy for Secure cookies (upstream Playwright
  # browsercontext-proxy.spec.ts PR-022 expects WebKit to omit them over http).
  defp sends_secure_loopback_cookies?(:playwright), do: not playwright_engine?(:webkit)
  defp sends_secure_loopback_cookies?(_driver), do: true

  defp cookie_response(request) do
    fixture_path = String.trim_trailing(request.request_path, request.path)

    case request.path do
      "/account/set" ->
        %{
          headers: [
            {"set-cookie", "root=one; Path=#{fixture_path}/"},
            {"set-cookie", "account=inside; Path=#{fixture_path}/account"},
            {"set-cookie", "theme=light; Path=#{fixture_path}/"}
          ],
          body: html()
        }

      "/replace" ->
        %{headers: [{"set-cookie", "theme=dark; Path=#{fixture_path}/"}], body: html()}

      "/delete" ->
        %{
          headers: [{"set-cookie", "theme=gone; Path=#{fixture_path}/; Max-Age=0"}],
          body: html()
        }

      _path ->
        %{body: html()}
    end
  end

  defp cookie_header(request) do
    Enum.find_value(request.headers, "", fn
      {"cookie", value} -> value
      _header -> nil
    end)
  end

  defp cookie_map(request) do
    request
    |> cookie_header()
    |> String.split(";", trim: true)
    |> Map.new(fn pair ->
      [name, value] = pair |> String.trim() |> String.split("=", parts: 2)
      {name, value}
    end)
  end

  defp html do
    "<!doctype html><html><body><p>Cookie observation</p></body></html>"
  end
end
