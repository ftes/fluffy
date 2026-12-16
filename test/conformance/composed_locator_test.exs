defmodule Fluffy.Conformance.ComposedLocatorTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy
  import Fluffy.Locator

  @tag driver: :playwright
  test "within/2 rejects a frame inside a chained locator" do
    session = session_for_html(:playwright, ~s(<section><iframe srcdoc="<p>In</p>"></iframe></section>))
    locator = within(by_css(frame_locator("iframe"), "p"), by_css("section"))

    assert_raise ArgumentError, ~r/Fluffy.Locator.within\/2: cannot enter a frame/, fn ->
      assert(session, count(locator, 1))
    end
  end

  for driver <- Drivers.html() do
    @tag driver: driver
    test "by_label reads labels outside its parent with #{driver}" do
      unquote(driver)
      |> session_for_html("""
      <label for="email">Email</label>
      <span id="name-label">Name</span>
      <section id="form"><input id="email"><input aria-labelledby="name-label"></section>
      <section id="other"><input id="unlabelled"></section>
      """)
      |> assert(count(by_label(by_css("#form"), "Email"), 1))
      |> assert(count(by_label(by_css("#form"), "Name"), 1))
      |> assert(count(by_label(by_css("#other"), "Email"), 0))
      |> assert(attribute(filter(by_css("section"), has: by_label("Email")), "id", "form"))
    end

    @tag driver: driver
    test "a chained locator searches its parent's descendants only with #{driver}" do
      outer = by_css("#outer")
      boxes = by_css(".box")

      unquote(driver)
      |> session_for_html("""
      <div id="outer" class="box" role="region" aria-label="Area" title="Hint" data-testid="area">
        <div id="inner" class="box"><p>Shared</p></div>
      </div>
      """)
      |> assert(count(by_css(outer, "#outer"), 0))
      |> assert(count(by_css(outer, ".box"), 1))
      |> assert(outer |> by_css(".box") |> first() |> attribute("id", "inner"))
      |> assert(count(by_role(outer, :region), 0))
      |> assert(count(by_title(outer, "Hint"), 0))
      |> assert(count(by_test_id(outer, "area"), 0))
      |> assert(count(by_text(by_css("p"), "Shared"), 1))
      |> assert(count(by_css(boxes, "p"), 1))
      |> assert(count(filter(boxes, has: by_css(".box")), 1))
      |> assert(attribute(filter(boxes, has: by_css(".box")), "id", "outer"))
    end
  end

  @table """
  <table>
    <tbody>
      <tr><td>a1</td><td>a2</td></tr>
      <tr><td>b1</td><td>b2</td></tr>
    </tbody>
  </table>
  """

  @tag driver: :playwright
  test "row-scoped unions and intersections return the same ordered cells as Playwright" do
    static = session_for_html(:static, @table)
    browser = session_for_html(:playwright, @table)
    row = by_css("tbody tr")
    cell = by_css("td")

    # Each cell's unique text identifies it in a single list read per driver.
    for child <- [
          or_(last(cell), first(cell)),
          or_(last(cell), cell),
          or_(last(cell), nth(cell, 2)),
          and_(last(cell), nth(cell, 1)),
          and_(last(cell), by_text("a2"))
        ] do
      locator = within(child, row)
      expected = all_text_contents(browser, locator)
      actual = all_text_contents(static, locator)

      assert actual == expected, "#{inspect(locator)}: Static #{inspect(actual)}, Playwright #{inspect(expected)}"
    end
  end

  for driver <- Drivers.html() do
    @tag driver: driver
    test "within resolves nth and first separately inside each parent with #{driver}", %{driver: driver} do
      cell = by_css("td")
      row = by_css("tbody tr")

      driver
      |> session_for_html(@table)
      |> assert(cell |> nth(1) |> within(row) |> text(["a2", "b2"]))
      |> assert(cell |> first() |> within(row) |> text(["a1", "b1"]))
      |> assert(count(within(cell, row), 4))
      |> assert(row |> by_css("td") |> nth(1) |> count(1))
      |> assert(row |> first() |> then(&within(cell, &1)) |> last() |> text("a2"))
      |> assert(count(within(cell, by_css("#missing")), 0))
    end

    @tag driver: driver
    test "within searches descendants only and counts a shared child once with #{driver}" do
      unquote(driver)
      |> session_for_html("""
      <div id="outer" class="box"><div id="inner" class="box"><p>Shared</p></div></div>
      """)
      |> assert(count(within(by_css(".box"), by_css(".box")), 1))
      |> assert(attribute(within(by_css(".box"), by_css(".box")), "id", "inner"))
      |> assert(count(within(by_css("p"), by_css(".box")), 1))
      |> assert(".box" |> by_css() |> first() |> within(by_css("#outer")) |> attribute("id", "inner"))
    end
  end

  for driver <- Drivers.html() do
    @tag driver: driver
    test "or_ deduplicates matches and returns them in document order with #{driver}" do
      locator = or_(by_text("Errol"), by_css("p"))

      unquote(driver)
      |> session_for_html("<p>Hedwig</p><p>Errol</p>")
      |> assert(text(locator, ["Hedwig", "Errol"]))
    end

    @tag driver: driver
    test "intersections and unions use current checked state on either side with #{driver}", %{driver: driver} do
      driver
      |> session_for_html("""
      <label><input id="enabled" type="checkbox">Enabled</label>
      <select aria-label="Plan"><option>Free</option><option>Pro</option></select>
      """)
      |> check(by_label("Enabled"))
      |> select_option(by_label("Plan"), "Pro")
      |> assert(count(and_(by_label("Enabled"), by_css(":checked")), 1))
      |> assert(count(and_(by_css(":checked"), by_label("Enabled")), 1))
      |> assert(count(or_(by_css("#missing"), by_css("option:checked")), 1))
      |> assert(count(or_(by_css("option:checked"), by_css("#missing")), 1))
      |> assert(
        "option"
        |> by_css()
        |> and_(by_css(":checked"))
        |> filter(has_text: ~r/^Pro$/)
        |> count(1)
      )
      |> uncheck(and_(by_label("Enabled"), by_css(":checked")))
      |> assert(count(and_(by_label("Enabled"), by_css(":checked")), 0))
    end

    @tag driver: driver
    test "anchored regex text filters retain the candidate and see its complete text with #{driver}" do
      session =
        session_for_html(unquote(driver), """
        <div data-candidate>Day</div>
        <div data-candidate>day</div>
        <div data-candidate><span>Day</span> type</div>
        <div data-candidate hidden> <span> Day </span> </div>
        <div data-candidate>Flat day</div>
        """)

      session
      |> assert(count(filter(by_css("[data-candidate]"), has_text: ~r/^\s*Day\s*$/), 2))
      |> assert(count(filter(by_css("[data-candidate]"), has_not_text: ~r/^\s*Day\s*$/), 3))
      |> assert(count(filter(by_css("[data-candidate]"), has_text: "Day"), 5))
      |> assert(count(filter(by_css("[data-candidate]"), has_text: ~r/^Day type$/), 1))
    end

    @tag driver: driver
    test "regular expressions match names and filter text with #{driver}" do
      unquote(driver)
      |> session_for_html("""
      <ul><li>Apple pie</li><li>Apple tart</li><li>Banana bread</li><li> Pro </li></ul>
      <section><button>  Save   draft </button></section>
      """)
      |> assert(count(by_role(:button, name: ~r/^save/i), 1))
      |> assert(count(by_role(:button, name: ~r/^save/), 0))
      |> assert(count(by_role(:button, name: ~r/^Save draft$/), 1))
      |> assert("li" |> by_css() |> filter(has_text: ~r/^Apple/) |> count(2))
      |> assert("li" |> by_css() |> filter(has_text: ~r/pie$/) |> count(1))
      |> assert("li" |> by_css() |> filter(has_not_text: ~r/^Apple/) |> count(2))
      |> assert("li" |> by_css() |> filter(has_text: ~r/^Pro$/) |> count(0))
      |> assert("li" |> by_css() |> filter(has_text: ~r/^ Pro $/) |> count(1))
      |> assert("section" |> by_css() |> filter(has: by_role(:button, name: ~r/draft$/)) |> count(1))
    end

    @tag driver: driver
    test "chains a child locator within its parent scope with #{driver}", %{driver: driver} do
      html = """
      <section id="vault"><button>Save</button></section>
      <section id="owlery"><button>Save</button></section>
      """

      locator = "#vault" |> by_css() |> by_role(:button, name: "Save")

      with_html(driver, html, fn session -> assert(session, count(locator, 1)) end)
    end

    @tag driver: driver
    test "does not let a child locator escape its parent scope with #{driver}", %{driver: driver} do
      html = "<section id=empty></section><button>Outside</button>"
      locator = "#empty" |> by_css() |> by_role(:button, name: "Outside")

      with_html(driver, html, fn session -> assert(session, count(locator, 0)) end)
    end

    @tag driver: driver
    test "filters candidates by descendant text with #{driver}", %{driver: driver} do
      html = "<ul><li>Potion 1</li><li>Potion 2</li></ul>"
      locator = "li" |> by_css() |> filter(has_text: "Potion 2")

      with_html(driver, html, fn session -> assert(session, count(locator, 1)) end)
    end

    @tag driver: driver
    test "filters candidates by a relative child locator with #{driver}", %{driver: driver} do
      html = """
      <article><h2>Available</h2><button>Buy</button></article>
      <article><h2>Unavailable</h2></article>
      """

      locator = "article" |> by_css() |> filter(has: by_role(:button, name: "Buy"))

      with_html(driver, html, fn session -> assert(session, count(locator, 1)) end)
    end

    @tag driver: driver
    test "uses zero-based nth and first/last positions with #{driver}", %{driver: driver} do
      html = "<ol><li>Zero</li><li>One</li><li>Two</li></ol>"

      with_html(driver, html, fn session ->
        session
        |> assert("li" |> by_css() |> first() |> by_text("Zero", exact: true) |> count(1))
        |> assert("li" |> by_css() |> nth(1) |> by_text("One", exact: true) |> count(1))
        |> assert("li" |> by_css() |> last() |> by_text("Two", exact: true) |> count(1))
        |> assert("li" |> by_css() |> nth(9) |> count(0))
      end)
    end

    @tag driver: driver
    test "scopes repeated rows to one of several tables with #{driver}", %{driver: driver} do
      html = """
      <table aria-label="Vaults">
        <tbody><tr><td>Shared row</td><td>Vault 713</td></tr></tbody>
      </table>
      <table aria-label="Ledgers">
        <tbody><tr><td>Shared row</td><td>Ledger 9</td></tr></tbody>
      </table>
      """

      vaults = by_role(:table, name: "Vaults", exact: true)
      shared_vault_row = vaults |> by_role(:row) |> filter(has_text: "Shared row")

      with_html(driver, html, fn session ->
        session
        |> assert(count(shared_vault_row, 1))
        |> assert(shared_vault_row |> by_text("Vault 713", exact: true) |> count(1))
        |> assert(shared_vault_row |> by_text("Ledger 9", exact: true) |> count(0))
      end)
    end
  end

  test "composed locators are plain serializable values" do
    locator =
      "article"
      |> by_css()
      |> filter(has: by_role(:button, name: "Buy"), has_text: "Available")
      |> nth(1)

    assert locator |> :erlang.term_to_binary() |> :erlang.binary_to_term() == locator
  end

  for driver <- Drivers.html() do
    @tag driver: driver
    test "intersects CSS and associated labels on the same control with #{driver}", %{driver: driver} do
      session =
        session_for_html(driver, """
        <label for="email">Email</label><input id="email">
        <label for="other">Email</label><input id="other">
        """)

      target = "#email" |> by_css() |> and_(by_label("Email", exact: true))

      session
      |> fill(target, "luna@hogwarts.example")
      |> assert(value(target, "luna@hogwarts.example"))
      |> assert("label" |> by_css() |> and_(by_label("Email")) |> count(0))
      |> set_html("<label for='other'>Email</label><input id='other'>")
      |> assert(count(target, 0))
    end

    @tag driver: driver
    test "retains node identity, order, composition and strictness with #{driver}", %{driver: driver} do
      session = session_for_html(driver, "<button>Save</button><button>Save</button><button>Other</button>")
      buttons = by_css("button")
      saves = and_(buttons, by_text("Save", exact: true))

      session
      |> assert(count(saves, 2))
      |> assert(saves |> first() |> and_(nth(buttons, 1)) |> count(0))
      |> assert(saves |> last() |> and_(nth(buttons, 1)) |> count(1))
      |> assert(buttons |> first() |> and_(nth(buttons, 1)) |> count(0))
      |> assert(saves |> and_(by_text("Other")) |> count(0))

      error = assert_raise Fluffy.OperationError, fn -> click(session, saves, timeout: 1_000) end
      assert error.message =~ "and_(by_text"
      assert error.message =~ if(driver == :playwright, do: "strict mode violation", else: "matched 2")
    end

    @tag driver: driver
    test "resolves the right side from the query root, including inside has filters with #{driver}", %{driver: driver} do
      session =
        session_for_html(driver, """
        <section id="one"><button>Save</button></section>
        <section id="two"><button>Save</button></section>
        """)

      session
      |> assert("section" |> by_css() |> and_(by_role(:button)) |> count(0))
      |> assert("#two button" |> by_css() |> and_(first(by_role(:button))) |> count(0))
      |> assert(
        "section"
        |> by_css()
        |> filter(has: "button" |> by_css() |> and_(first(by_role(:button))))
        |> count(2)
      )
      |> assert(
        "section"
        |> by_css()
        |> filter(has_not: "button" |> by_css() |> and_(by_text("Save")))
        |> count(0)
      )
      |> assert("section" |> by_css() |> and_(by_css("#two")) |> by_role(:button) |> count(1))
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "intersections act on and re-resolve LiveView renders with #{driver}", %{driver: driver} do
      session = start_session(driver)
      flute = "button" |> by_css() |> and_(by_role(:button, name: "Play the flute"))

      session
      |> visit("/live/three-heads")
      |> click(flute)
      |> assert(visible(by_text("Sleeping heads: 1")))
      |> click(flute)
      |> assert(visible(by_text("Sleeping heads: 2")))
    end
  end

  for driver <- Drivers.backends() do
    @tag driver: driver
    test "regular expressions act on LiveView renders with #{driver}", %{driver: driver} do
      driver
      |> start_session()
      |> visit("/live/nested")
      |> click(by_role(:button, name: ~r/^Increment/))
      |> assert("p" |> by_css() |> filter(has_text: ~r/^Child count: 1$/) |> visible())
    end
  end

  test "filter takes no exact: option" do
    assert_raise NimbleOptions.ValidationError, ~r/:exact/, fn -> filter(by_css("li"), has_text: "Pro", exact: true) end
  end

  test "intersections remain serializable and describe both operands" do
    locator = "#email" |> by_css() |> and_(by_label("Email", exact: true))
    assert locator |> :erlang.term_to_binary() |> :erlang.binary_to_term() == locator
    assert inspect(locator) == ~s{#Fluffy.Locator<by_css("#email") |> and_(by_label("Email", exact: true))>}
  end
end
