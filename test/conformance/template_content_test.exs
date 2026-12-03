defmodule Fluffy.Conformance.TemplateContentTest do
  use Fluffy.Support.Case, async: true
  use Fluffy.Assert

  import Fluffy.Locator

  # A template's content lives outside the document: no locator finds it, and it
  # adds nothing to the text of the elements around it.
  @html """
  <p>Shown</p>
  <template>
    <p>Shown</p>
    <button>Ghost button</button>
    <label>Ghost <input></label>
    <img alt="Ghost" title="Ghost" data-testid="ghost">
    <input placeholder="Ghost">
  </template>
  <div id="outer">Outer<template> Inner</template></div>
  <label>Name<template> Nick</template> <input></label>
  <span id="mail">Email<template> Address</template></span><input aria-labelledby="mail">
  <button>Go<template> away</template></button>
  """

  for driver <- Drivers.html() do
    @tag driver: driver
    test "ignores template content with #{driver}" do
      unquote(driver)
      |> session_for_html(@html)
      |> assert("Shown" |> by_text(exact: true) |> count(1))
      |> assert("Outer" |> by_text(exact: true) |> count(1))
      |> assert("Inner" |> by_text() |> count(0))
      |> assert("div" |> by_css() |> filter(has_text: "Inner") |> count(0))
      |> assert("#outer" |> by_css() |> text("Outer"))
      |> assert("template p, template button" |> by_css() |> count(0))
      |> assert("Name" |> by_label(exact: true) |> count(1))
      |> assert("Nick" |> by_label() |> count(0))
      |> assert("Email" |> by_label(exact: true) |> count(1))
      |> assert("Address" |> by_label() |> count(0))
      |> assert(:button |> by_role(name: "Go", exact: true) |> count(1))
      |> assert(:button |> by_role(name: "Ghost button") |> count(0))
      |> assert("Ghost" |> by_label() |> count(0))
      |> assert("Ghost" |> by_alt_text() |> count(0))
      |> assert("Ghost" |> by_title() |> count(0))
      |> assert("ghost" |> by_test_id() |> count(0))
      |> assert("Ghost" |> by_placeholder() |> count(0))
    end
  end
end
