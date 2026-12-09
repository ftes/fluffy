defmodule Fluffy.Expect do
  # The value `Fluffy.Assert`'s constructors build (`t:Fluffy.Assert.expectation/0`), run by
  # `Fluffy.Assert.assert/2` and `refute/2`.
  @moduledoc false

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
