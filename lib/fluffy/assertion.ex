defmodule Fluffy.Assertion do
  @moduledoc """
  A typed expectation built by `Fluffy.Assert` when asserting on a locator,
  page or callback. Run it with `Fluffy.Assert.assert/2` or `Fluffy.Assert.refute/2`.
  """

  alias Fluffy.Locator

  @enforce_keys [:target, :kind]
  defstruct [:target, :kind, :expected, :description, options: [], negated?: false]

  @type target :: {:locator, Locator.t()} | :page

  @type kind ::
          :accessible_description
          | :accessible_error_message
          | :accessible_name
          | :aria_snapshot
          | :attached
          | :attribute
          | :checked
          | :class
          | :contain_class
          | :contain_text
          | :count
          | :css
          | :disabled
          | :editable
          | :empty
          | :enabled
          | :focused
          | :hidden
          | :id
          | :in_viewport
          | :js_property
          | :opener
          | :pass
          | :poll
          | :role
          | :screenshot
          | :text
          | :title
          | :url
          | :value
          | :values
          | :visible

  @type t :: %__MODULE__{
          target: target(),
          kind: kind(),
          expected: term(),
          description: String.t() | nil,
          options: keyword(),
          negated?: boolean()
        }
end
