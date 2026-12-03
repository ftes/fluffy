defmodule Fluffy.Support.Web.LocatorFixturesLive do
  @moduledoc false

  use Phoenix.LiveView

  @markups %{
    "scopes" => """
    <section id="one"><div id="inner"><p class="in">Inside</p></div></section>
    <p class="out">Outside</p>
    """,
    "form" => """
    <form id="owl-form"><label>Owl <input name="owl"></label></form>
    """
  }

  def markup(name), do: Map.fetch!(@markups, name)

  @impl true
  def mount(%{"markup" => name}, _session, socket) do
    {:ok, assign(socket, :name, name)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main>
      {Phoenix.HTML.raw(markup(@name))}
    </main>
    """
  end
end
