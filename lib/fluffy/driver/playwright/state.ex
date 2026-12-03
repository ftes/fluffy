defmodule Fluffy.Driver.Playwright.State do
  @moduledoc false

  @enforce_keys [:page, :frame]
  defstruct [:page, :frame, :document_identity]

  @type t :: %__MODULE__{
          page: Playwright.Page.t(),
          frame: Playwright.Frame.t(),
          document_identity: String.t() | nil
        }

  # A page's document is unknown until Fluffy reads it.
  def new(browser_page) do
    %__MODULE__{page: browser_page, frame: Playwright.Page.main_frame(browser_page)}
  end
end
