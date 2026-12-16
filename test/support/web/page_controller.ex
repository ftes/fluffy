defmodule Fluffy.Support.Web.PageController do
  @moduledoc false

  use Phoenix.Controller, formats: [:html], layouts: []

  alias Fluffy.Support.Repo

  # A raised request (`Fluffy.ServerTraceTest`).
  def burnt_howler(_conn, _params), do: raise("the Howler burst into flames")

  def health(conn, _params) do
    send_resp(conn, 200, "ok")
  end

  # The body is the root: a wrapper would match selectors in a test, and a main
  # one would also stop any header or footer there being a landmark.
  def harness(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <title>Fluffy test stage</title>
        <script type="module" src="/assets/test_browser.js"></script>
      </head>
      <body id="fluffy-test-root"></body>
    </html>
    """)
  end

  def static(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Sleeping chamber</title></head>
      <body><main><h1>The guardian sleeps</h1><p>The flute has done its work.</p></main></body>
    </html>
    """)
  end

  # Markup whose serialization differs from LazyHTML's own: comments around <html>, void
  # elements, escapes and raw text. No script runs, so the browser's DOM is the markup's.
  def notice_board(conn, _params) do
    send_html(conn, """
    <!-- Posted by Argus Filch -->
    <!doctype html>
    <html lang="en">
      <head>
        <meta charset="utf-8">
        <title>
          Hogwarts   notice board
        </title>
      </head>
      <body>
        <h1 title='The "official" board' data-houses="Gryffindor &amp; Slytherin">Notices &amp; owls</h1>
        <p>Fred&nbsp;&amp;&nbsp;George's<br>Wizard Wheezes &lt;opening soon&gt;</p>
        <img alt="A snowy owl">
        <form>
          <input name="owl" value="Errol" aria-label="Owl">
          <label><input type="checkbox" name="post">Owl post</label>
          <textarea name="letter" aria-label="Letter">Dear Harry</textarea>
        </form>
        <svg viewBox="0 0 10 10"><circle r="1"/></svg>
        <math><annotation-xml encoding="text/html">Owl<br>post</annotation-xml></math>
        <math><mi><mglyph><style>a&amp;b</style></mglyph></mi></math>
        <math><annotation-xml encoding="Application/XHTML+XML"><br></annotation-xml><mo><malignmark><style>a&amp;b</style></malignmark></mo></math>
        <script type="text/plain">if (owls < 3 && post) send("Hedwig")</script></body>
    </html>
    <!-- Taken down at midnight -->
    """)
  end

  # Renders a LiveView at a URL that does not route to it, so LiveView rejects
  # its connection as unauthorized, as after a live_session change.
  def unrouted_live(conn, _params) do
    Phoenix.LiveView.Controller.live_render(conn, Fluffy.Support.Web.DestinationLive, router: Fluffy.Support.Web.Router)
  end

  def embedded_ready(conn, %{"topic" => topic} = params) do
    delay = String.to_integer(params["delay"] || "100")

    views =
      for id <- ["first", "second"] do
        conn
        |> Phoenix.Component.live_render(Fluffy.Support.Web.RedirectReadyLive,
          id: id,
          session: %{"topic" => topic, "delay" => delay}
        )
        |> Phoenix.HTML.Safe.to_iodata()
      end

    send_html(
      conn,
      IO.iodata_to_binary([
        "<html><head><meta name='csrf-token' content='",
        Plug.CSRFProtection.get_csrf_token(),
        "'><script type='module' src='/assets/test_browser.js'></script></head><body>",
        views,
        "</body></html>"
      ])
    )
  end

  def redirect_live_ready(conn, %{"topic" => topic}) do
    redirect(conn, to: "/live/redirect-ready?topic=#{URI.encode_www_form(topic)}")
  end

  def redirect_loop(conn, _params), do: redirect(conn, to: "/redirect/loop")

  def prophet(conn, _params) do
    conn
    |> Plug.Conn.put_resp_header("content-disposition", ~s(attachment; filename="daily_prophet.csv"))
    |> Plug.Conn.put_resp_content_type("text/csv")
    |> Plug.Conn.send_resp(200, "id\n1\n")
  end

  def click_source(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Chamber entrance</title></head>
      <body><main><a href="/chamber">Enter the chamber</a></main></body>
    </html>
    """)
  end

  def live_source(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Live chamber entrance</title></head>
      <body><main><a href="/live/chamber-map">Enter the live chamber</a></main></body>
    </html>
    """)
  end

  def client_navigation(conn, %{"topic" => topic}) do
    destination = "/live/redirect-ready?topic=#{URI.encode_www_form(topic)}"

    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Client navigation</title></head>
      <body>
        <main>
          <button type="button" onclick="location.assign('#{destination}')">Assign ready</button>
          <button type="button" onclick="location.replace('#{destination}')">Replace ready</button>
        </main>
      </body>
    </html>
    """)
  end

  def history_source(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Secret passage entrance</title></head>
      <body><main><button type="button" onclick="location.assign('/actions/history-target')">Open secret passage</button></main></body>
    </html>
    """)
  end

  def history_target(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Hidden chamber</title></head>
      <body><main><button type="button" onclick="history.back()">Back to chamber entrance</button></main></body>
    </html>
    """)
  end

  def disconnected_live_root(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Sleeping Live guardian</title></head>
      <body><main data-phx-main>The guardian is disconnected</main></body>
    </html>
    """)
  end

  def history_push_state(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Enchanted passage</title></head>
      <body>
        <main>
          <button type="button" onclick="this.closest('main').setAttribute('data-phx-main', ''); history.pushState({}, '', '?step=pushed')">Reveal secret passage</button>
        </main>
      </body>
    </html>
    """)
  end

  def session_start(conn, params) do
    conn
    |> put_session(:identity, params["identity"] || "anonymous")
    |> redirect(to: "/live/session")
  end

  def session_hand_off(conn, params) do
    conn
    |> put_session(:identity, params["identity"])
    |> redirect(to: "/session/show")
  end

  def marauders_map(conn, params) do
    conn
    |> Plug.Conn.put_resp_header("content-disposition", ~s(attachment; filename="marauders_map.csv"))
    |> Plug.Conn.put_resp_content_type("text/csv")
    |> Plug.Conn.send_resp(200, "student\n#{params["identity"]}\n")
  end

  def enrol(conn, %{"student" => student}) do
    send_html(conn, """
    <main>
      <p>Enrolled #{Plug.HTML.html_escape(student["email"])}</p>
      <p>Password: #{Plug.HTML.html_escape(student["password"])}</p>
      <p>Motto: #{Plug.HTML.html_escape(student["motto"])}</p>
    </main>
    """)
  end

  def session_show(conn, _params) do
    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Static session</title></head>
      <body><main><p>Static identity: #{get_session(conn, :identity)}</p></main></body>
    </html>
    """)
  end

  def initial_connection_static(conn, _params) do
    principal = conn.assigns.initial_principal

    send_html(conn, "<main>Static initial principal: #{principal}</main>")
  end

  def initial_connection_redirect(conn, _params) do
    principal = conn.assigns.initial_principal

    conn
    |> put_session(:redirect_principal, principal)
    |> redirect(to: "/initial-connection/redirected")
  end

  def initial_connection_redirected(conn, _params) do
    case get_session(conn, :redirect_principal) do
      nil -> send_html(conn, "<main>Initial authorization required</main>", 403)
      principal -> send_html(conn, "<main>Redirected cookie principal: #{principal}</main>")
    end
  end

  def database(conn, _params) do
    %{rows: rows} = Repo.query!("SELECT value FROM fluffy_records ORDER BY value")
    values = Enum.map_join(rows, ", ", &hd/1)

    send_html(conn, """
    <!doctype html>
    <html lang="en">
      <head><meta charset="utf-8"><title>Database fixture</title></head>
      <body>
        <main>
          <p>Static values: #{values}</p>
          <a href="/live/database">Open database LiveView</a>
        </main>
      </body>
    </html>
    """)
  end

  def databases(conn, _params) do
    %{rows: [[first]]} = Repo.query!("SELECT current_database()")
    %{rows: [[second]]} = Fluffy.Support.RepoTwo.query!("SELECT current_database()")
    send_html(conn, "<main>Repos: #{first}, #{second}</main>")
  end

  defp send_html(conn, html, status \\ 200) do
    conn
    |> put_resp_content_type("text/html")
    |> send_resp(status, html)
  end
end
