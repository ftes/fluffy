defmodule Fluffy.Support.PlaywrightMembers do
  # How Fluffy covers each member of the Playwright facade it builds on, checked
  # against the installed Playwright by `Fluffy.Support.PlaywrightMembersTest`. Review it on a
  # Playwright upgrade: new members are unclassified, removed ones stale.
  #
  #   * `:wrapped` - a Fluffy function or value field of the same name in `counterparts/1`.
  #   * `{:renamed, {module, fun, arity}}` - the Fluffy function that covers it.
  #   * `{:unwrap, reason}` - not wrapped, but safe natively: on the page through
  #     `Fluffy.unwrap/2`, on a locator through `Fluffy.Playwright.unwrap/3`, or on a
  #     value through `Fluffy.unwrap_and_return/2`. "gap:" marks candidates for a Fluffy API.
  #   * `{:denied, reason}` - breaks Fluffy's tracking or ownership when called natively.
  #   * `{:na, reason}` - not applicable: legacy, deprecated, or tooling.
  @moduledoc false

  alias Fluffy.Playwright.Keyboard
  alias Fluffy.Playwright.Mouse

  @classifications_path Path.join(__DIR__, "playwright_classifications.json")

  @legacy {:na, "selector-string duplicate of a Locator member"}
  @discouraged {:na, "deprecated or discouraged upstream"}
  @tooling {:na, "debugging or authoring tool"}
  @native_locator {:unwrap, "gap: on the native locator of Fluffy.Playwright.unwrap/3"}
  @native_read {:unwrap, "non-retrying read through Fluffy.Playwright.unwrap_and_return/3; prefer an expectation"}
  @native_page {:unwrap, "on the page of Fluffy.unwrap/2"}
  @page_gap {:unwrap, "gap: on the page of Fluffy.unwrap/2"}
  @native_value {:unwrap, "gap: on the Playwright value of Fluffy.unwrap_and_return/2"}
  @native_event {:unwrap, "gap: listen natively inside Fluffy.unwrap/2"}
  @event_value {:unwrap, "on the Playwright value an event delivers, as in Playwright"}
  @own_timeouts {:denied,
                 "the defaults are config, as in Playwright Test: the resolved action and navigation " <>
                   "timeouts, which the session sets on its context"}
  @own_listeners {:denied, "removes the listeners Fluffy relies on for pages and events"}
  @own_document {:denied, "replaces the tracked document outside navigation tracking"}

  @selector_legacy ~w(check click dblclick dispatch_event drag_and_drop eval_on_selector eval_on_selector_all
                      fill focus get_attribute hover inner_html inner_text input_value is_checked is_disabled
                      is_editable is_enabled is_hidden is_visible press query_selector query_selector_all
                      select_option set_checked set_input_files tap text_content type uncheck wait_for_selector)a

  @by %{
    get_by_alt_text: :by_alt_text,
    get_by_label: :by_label,
    get_by_placeholder: :by_placeholder,
    get_by_role: :by_role,
    get_by_test_id: :by_test_id,
    get_by_text: :by_text,
    get_by_title: :by_title
  }

  # Scoped locator builders (scope, value, options).
  # `by_test_id` takes no options, as `getByTestId`.
  defp by(arity) do
    for {upstream, fluffy} <- @by,
        do: {[upstream], {:renamed, {Fluffy.Locator, fluffy, if(fluffy == :by_test_id, do: 2, else: arity)}}}
  end

  @doc "Fluffy modules searched for a `:wrapped` member."
  def counterparts(Playwright.Locator), do: [Fluffy.Locator, Fluffy, Fluffy.Playwright]
  def counterparts(Playwright.Expect), do: [Fluffy.Assert]
  def counterparts(Playwright.Page), do: [Fluffy, Fluffy.Playwright, Fluffy.Page]
  def counterparts(Playwright.FrameLocator), do: [Fluffy.FrameLocator]
  def counterparts(Playwright.BrowserContext), do: [Fluffy, Fluffy.Playwright]
  def counterparts(Playwright.Clock), do: [Fluffy.Playwright.Clock]
  def counterparts(Playwright.Keyboard), do: [Keyboard]
  def counterparts(Playwright.Mouse), do: [Mouse]
  def counterparts(Playwright.Download), do: [Fluffy.Download]
  def counterparts(Playwright.FileChooser), do: [Fluffy.FileChooser]
  def counterparts(:event), do: [Fluffy.Event]
  def counterparts(_module), do: []

  @doc "Facade modules and their members, `[{[fun], classification}]`."
  def members, do: apply_classifications(member_table(), "members")

  defp member_table do
    %{
      Playwright.Locator =>
        [
          {~w(and_ or_ filter first last nth content_frame frame_locator)a, :wrapped},
          {~w(click fill check uncheck select_option press set_input_files)a, :wrapped},
          {~w(hover drag_to press_sequentially focus blur wait_for bounding_box aria_snapshot)a, :wrapped},
          {~w(evaluate evaluate_all wait_for_function drop all within)a, :wrapped},
          {~w(clear set_checked dblclick tap dispatch_event select_text scroll_into_view_if_needed screenshot)a,
           :wrapped},
          {[:locator], {:renamed, {Fluffy.Locator, :by_css, 2}}},
          {[:visible], {:renamed, {Fluffy.Locator, :filter, 2}}},
          {~w(evaluate_handle aria_snapshot_json)a, @native_locator},
          {~w(text_content inner_text all_text_contents all_inner_texts get_attribute input_value)a, :wrapped},
          {~w(count inner_html is_checked is_disabled is_editable is_enabled is_hidden is_visible)a, @native_read},
          {~w(describe description to_string normalize)a, {:na, "names a native locator; Fluffy locators inspect"}},
          {[:page], {:renamed, {Fluffy.Playwright, :current_page, 1}}},
          {~w(highlight hide_highlight)a, @tooling},
          {~w(element_handle element_handles)a, {:na, "ElementHandle is discouraged upstream"}},
          {[:type], @discouraged}
        ] ++ by(3),
      Playwright.Expect =>
        expectations([
          {:to_have_count, :count, 3},
          {:to_be_visible, :visible, 2},
          {:to_be_disabled, :disabled, 2},
          {:to_be_editable, :editable, 2},
          {:to_be_enabled, :enabled, 2},
          {:to_be_focused, :focused, 2},
          {:to_be_checked, :checked, 2},
          {:to_have_value, :value, 3},
          {:to_have_values, :values, 3},
          {:to_have_text, :text, 3},
          {:to_contain_text, :contain_text, 3},
          {:to_have_attribute, :attribute, 4},
          {:to_have_class, :class, 3},
          {:to_contain_class, :contain_class, 3},
          {:to_have_id, :id, 3},
          {:to_be_attached, :attached, 2},
          {:to_be_hidden, :hidden, 2},
          {:to_be_empty, :empty, 2},
          {:to_be_in_viewport, :in_viewport, 2},
          {:to_have_css, :css, 4},
          {:to_have_js_property, :js_property, 4},
          {:to_have_screenshot, :match_screenshot, 2},
          {:to_have_role, :role, 3},
          {:to_have_accessible_name, :accessible_name, 3},
          {:to_have_accessible_description, :accessible_description, 3},
          {:to_have_accessible_error_message, :accessible_error_message, 3},
          {:to_match_aria_snapshot, :match_aria_snapshot, 3},
          {:to_have_title, :page_title, 2},
          {:to_have_url, :page_url, 2},
          {:to_pass, :pass, 2}
        ]) ++
          [
            {[:not_], {:renamed, {Fluffy.Assert, :refute, 2}}},
            {[:poll], :wrapped},
            {~w(to_be_ok not_to_be_ok)a, {:na, "APIResponse assertion"}},
            {~w(to_match_snapshot not_to_match_snapshot)a, {:na, "value assertion: call it on the value"}},
            {[:soft], {:unwrap, "gap: soft matchers on the native locator of Fluffy.Playwright.unwrap/3"}},
            {[:message], {:unwrap, "gap: custom expect messages on the native locator of Fluffy.Playwright.unwrap/3"}}
          ],
      Playwright.Page =>
        [
          {~w(reload go_back go_forward url opener evaluate screenshot on once off)a, :wrapped},
          {~w(set_viewport_size viewport_size emulate_media wait_for_function wait_for_load_state add_script_tag
              add_style_tag aria_snapshot pdf bring_to_front content title local_storage session_storage)a, :wrapped},
          {[:keyboard], {:renamed, {Keyboard, :press, 3}}},
          {[:mouse], {:renamed, {Mouse, :click, 4}}},
          {[:goto], {:renamed, {Fluffy, :visit, 2}}},
          {[:close], {:renamed, {Fluffy.Playwright, :close_page, 2}}},
          {[:add_listener], {:renamed, {Fluffy, :on, 4}}},
          {[:remove_listener], {:renamed, {Fluffy, :off, 4}}},
          {[:wait_for_event], {:renamed, {Fluffy, :wait_for, 3}}},
          {[:expect_event], {:renamed, {Fluffy.Assert, :assert_event, 3}}},
          {[:expect_download], {:renamed, {Fluffy.Event, :download, 1}}},
          {[:expect_popup], {:renamed, {Fluffy.Event, :popup, 1}}},
          {[:expect_file_chooser], {:renamed, {Fluffy.Event, :file_chooser, 1}}},
          {~w(expect_request wait_for_request)a, {:renamed, {Fluffy.Event, :request, 1}}},
          {~w(expect_response wait_for_response)a, {:renamed, {Fluffy.Event, :response, 1}}},
          {[:locator], {:renamed, {Fluffy.Locator, :by_css, 1}}},
          {[:frame_locator], {:renamed, {Fluffy.Locator, :frame_locator, 1}}},
          {[:expect_console_message], {:renamed, {Fluffy.Event, :console, 1}}},
          {[:expect_request_finished], {:renamed, {Fluffy.Event, :request_finished, 1}}},
          {[:expect_websocket], {:renamed, {Fluffy.Event, :web_socket, 1}}},
          {[:expect_worker], {:renamed, {Fluffy.Event, :worker, 1}}},
          {~w(route unroute unroute_all)a, :wrapped},
          {~w(route_from_har route_web_socket touchscreen aria_snapshot_json add_locator_handler remove_locator_handler)a,
           @page_gap},
          {~w(wait_for_url add_init_script expose_binding expose_function set_extra_http_headers console_messages
              clear_console_messages page_errors clear_page_errors requests workers context main_frame frame
              frames request coverage video screencast
              is_closed evaluate_handle prepend_listener clock pause)a, @native_page},
          {[:remove_all_listeners], @own_listeners},
          {~w(set_default_timeout set_default_navigation_timeout)a, @own_timeouts},
          {[:set_content], @own_document},
          {~w(pick_locator cancel_pick_locator hide_highlight get_by_ref webmcp request_gc)a, @tooling},
          {~w(expect_navigation wait_for_navigation wait_for_timeout)a, @discouraged},
          {@selector_legacy, @legacy}
        ] ++ for({upstream, fluffy} <- @by, do: {[upstream], {:renamed, {Fluffy.Locator, fluffy, 2}}}),
      Playwright.Frame => [
        {~w(url page parent_frame)a, @event_value},
        {~w(name child_frames is_detached title frame_element goto evaluate evaluate_handle wait_for_load_state
              wait_for_url wait_for_function content add_script_tag add_style_tag locator frame_locator)a,
         {:unwrap, "on the frame of Fluffy.unwrap/2; Fluffy locators resolve from the page"}},
        {Map.keys(@by), {:unwrap, "on the frame of Fluffy.unwrap/2; Fluffy locators resolve from the page"}},
        {[:set_content], @own_document},
        {~w(expect_navigation wait_for_navigation wait_for_timeout)a, @discouraged},
        {[:webmcp], @tooling},
        {@selector_legacy, @legacy}
      ],
      Playwright.FrameLocator =>
        [
          {[:owner], :wrapped},
          {[:locator], {:renamed, {Fluffy.Locator, :by_css, 2}}},
          {[:frame_locator], {:renamed, {Fluffy.Locator, :frame_locator, 2}}},
          {~w(first last nth)a, {:na, "select the iframe on the owner: owner |> first() |> content_frame()"}}
        ] ++ by(3),
      Playwright.BrowserContext => [
        {~w(add_cookies cookies clear_cookies storage_state new_page pages add_init_script)a, :wrapped},
        {[:tracing], {:denied, "Playwright.Test records the trace: config or `@tag Playwright.Test.use(trace: :on)`"}},
        {[:on], {:renamed, {Fluffy, :on, 4}}},
        {[:once], {:renamed, {Fluffy, :once, 4}}},
        {[:off], {:renamed, {Fluffy, :off, 4}}},
        {[:add_listener], {:renamed, {Fluffy, :on, 4}}},
        {[:remove_listener], {:renamed, {Fluffy, :off, 4}}},
        {[:wait_for_event], {:renamed, {Fluffy, :wait_for, 3}}},
        {[:expect_event], {:renamed, {Fluffy.Assert, :assert_event, 3}}},
        {[:expect_page], {:renamed, {Fluffy.Event, :page, 1}}},
        {[:expect_console_message], @native_event},
        {~w(grant_permissions clear_permissions set_geolocation set_offline set_http_credentials)a, :wrapped},
        {[:set_extra_http_headers], :wrapped},
        {~w(route unroute unroute_all)a, :wrapped},
        {~w(route_from_har route_web_socket)a, {:unwrap, "gap: on Playwright.Page.context/1 inside Fluffy.unwrap/2"}},
        {[:set_storage_state], :wrapped},
        {~w(expose_binding expose_function clock browser
            background_pages service_workers new_cdp_session credentials debugger request is_closed
            prepend_listener)a, {:unwrap, "on Playwright.Page.context/1 inside Fluffy.unwrap/2"}},
        {[:close], {:denied, "the session owns its context; use Fluffy.close_session/1"}},
        {[:remove_all_listeners], @own_listeners},
        {~w(set_default_timeout set_default_navigation_timeout)a, @own_timeouts}
      ],
      Playwright.Keyboard => [{~w(down insert_text press type up)a, :wrapped}],
      Playwright.Mouse => [{~w(click dblclick down move up wheel)a, :wrapped}],
      Playwright.Touchscreen => [{[:tap], {:unwrap, "page-global input on Playwright.Page.touchscreen/1"}}],
      Playwright.Dialog => [{~w(accept dismiss page type message default_value)a, @event_value}],
      Playwright.Download => [
        {~w(suggested_filename url page)a, :wrapped},
        {[:save_as], {:renamed, {Fluffy.Download, :save_as, 2}}},
        {[:create_read_stream], {:renamed, {Fluffy.Download, :read, 2}}},
        {[:path], :wrapped},
        {~w(failure delete cancel)a, {:unwrap, "on Playwright.Download inside Fluffy.unwrap_and_return/2"}}
      ],
      Playwright.FileChooser => [
        {[:page], :wrapped},
        {[:is_multiple], {:renamed, {Fluffy.FileChooser, :multiple?, 1}}},
        {[:set_files], {:renamed, {Fluffy, :set_input_files, 4}}},
        {[:element], @native_value}
      ],
      Playwright.Request => [
        {~w(url method headers resource_type post_data failure redirected_from redirected_to all_headers header_value
            post_data_json frame timing sizes response headers_array post_data_buffer is_navigation_request
            existing_response service_worker)a, @event_value}
      ],
      Playwright.Response => [
        {~w(url status status_text headers request ok body text json all_headers header_value header_values
            security_details server_addr finished frame headers_array http_version from_service_worker)a, @event_value}
      ],
      Playwright.Route => [
        {~w(abort continue fallback fulfill request fetch)a,
         {:unwrap, "on the Playwright route a route/4 handler receives"}}
      ],
      Playwright.ConsoleMessage => [{~w(location page text timestamp type args worker)a, @event_value}],
      Playwright.WebError => [
        {~w(error location page)a, {:unwrap, "gap: from a native web_error listener"}}
      ],
      Playwright.Clock => [
        {~w(install pause_at run_for fast_forward resume set_fixed_time set_system_time)a, :wrapped}
      ],
      Playwright.Tracing => [
        {~w(start stop stop_chunk)a,
         {:denied, "Playwright.Test records the trace: config or `@tag Playwright.Test.use(trace: :on)`"}},
        {~w(group group_end)a, {:renamed, {Fluffy, :step, 4}}},
        {~w(start_chunk start_har stop_har)a, {:unwrap, "on Playwright.BrowserContext.tracing/1"}}
      ]
    }
  end

  @doc "Facade modules with events (`@type event`) and their events, `[{[event], classification}]`."
  def events, do: apply_classifications(event_table(), "events")

  defp event_table do
    %{
      Playwright.Page => [
        {~w(close console crash dialog dom_content_loaded download file_chooser frame_attached frame_detached
            frame_navigated load page_error popup request request_failed request_finished response web_socket
            worker)a, :wrapped},
        {[:dialog_closed], @native_event}
      ],
      Playwright.BrowserContext => [
        {~w(page request response request_failed request_finished)a, :wrapped},
        {~w(console dialog dialog_closed download frame_attached frame_detached frame_navigated page_close page_load
            web_error background_page service_worker)a, @native_event},
        {[:close], {:na, "the session owns its context"}}
      ]
    }
  end

  # The release workflow supplies names and classification data. Keep executable inventory logic here.
  defp apply_classifications(table, kind) do
    overrides = @classifications_path |> File.read!() |> Jason.decode!() |> Map.get(kind, %{})

    Enum.reduce(overrides, table, fn {module, changes}, table ->
      module = Module.concat([module])
      changes = Map.new(changes, fn {name, classification} -> {String.to_atom(name), classification} end)

      groups =
        for {names, classification} <- Map.get(table, module, []),
            remaining = Enum.reject(names, &Map.has_key?(changes, &1)),
            remaining != [],
            do: {remaining, classification}

      additions =
        for {name, classification} <- Enum.sort(changes), classification != nil do
          {[name], data_classification(classification)}
        end

      case groups ++ additions do
        [] -> Map.delete(table, module)
        groups -> Map.put(table, module, groups)
      end
    end)
  end

  defp data_classification(["wrapped"]), do: :wrapped
  defp data_classification(["unwrap", reason]), do: {:unwrap, reason}
  defp data_classification(["denied", reason]), do: {:denied, reason}
  defp data_classification(["na", reason]), do: {:na, reason}

  @doc """
  Exact upstream keys for wrappers outside the native option tables. Keep omissions
  explicit so adding an option to an existing exception also triggers review.
  """
  def other_options do
    # Event waits use Fluffy.Event predicates and timeouts, without cancellation signals.
    events = ~w(wait_for_event expect_event expect_download expect_popup expect_file_chooser
                expect_console_message expect_request_finished expect_websocket expect_worker)a
    requests = ~w(expect_request expect_response wait_for_request wait_for_response)a

    groups = [
      {Playwright.Page, events, [:predicate, :signal, :timeout]},
      {Playwright.Page, requests, [:signal, :timeout]},
      {Playwright.BrowserContext, [:wait_for_event, :expect_event, :expect_page], [:predicate, :signal, :timeout]},
      # visit takes a path, close_page owns the page lifecycle and set_input_files takes only the timeout.
      {Playwright.Page, [:goto], [:referer, :signal, :timeout, :wait_until]},
      {Playwright.Page, [:close], [:reason, :run_before_unload]},
      {Playwright.FileChooser, [:set_files], [:no_wait_after, :signal, :timeout]},
      # Page evaluation and init scripts take a JS argument, without exposing functions.
      {Playwright.Page, [:evaluate], [:expose_functions]},
      {Playwright.BrowserContext, [:add_init_script], [:expose_functions]},
      # Dedicated schemas or direct passthrough. Routes always operate on the context.
      {Playwright.Page, [:add_script_tag], [:content, :path, :type, :url]},
      {Playwright.Page, [:add_style_tag], [:content, :path, :url]},
      {Playwright.Page, [:route], [:times]},
      {Playwright.Page, [:unroute_all], [:behavior]},
      {Playwright.Tracing, [:group], [:location]},
      {Playwright.BrowserContext, [:route], [:times]},
      {Playwright.BrowserContext, [:clear_cookies], [:domain, :name, :path]},
      {Playwright.BrowserContext, [:grant_permissions], [:origin]},
      {Playwright.BrowserContext, [:storage_state], [:credentials, :indexed_db, :opfs, :path]}
    ]

    for {module, names, keys} <- groups, name <- names, into: %{}, do: {{module, name}, keys}
  end

  # Apply the same constructor with `Fluffy.Assert.refute/2` for a negated matcher.
  defp expectations(matchers) do
    for {upstream, fluffy, arity} <- matchers do
      {[upstream, :"not_#{upstream}"], {:renamed, {Fluffy.Assert, fluffy, arity}}}
    end
  end
end
