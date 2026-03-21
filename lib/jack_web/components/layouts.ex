defmodule JackWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use JackWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <header class="navbar px-4 sm:px-6 lg:px-8">
      <div class="flex-1">
        <.link navigate={~p"/"} class="flex-1 flex w-fit items-center gap-2">
          <img src={~p"/images/jack-logo.png"} width="36" height="36" class="rounded-full" />
          <span class="text-lg font-semibold">Jack</span>
        </.link>
      </div>
      <div class="flex-none">
        <ul class="flex flex-column px-1 space-x-4 items-center">
          <li>
            <.theme_toggle />
          </li>
          <li>
            <.button navigate={~p"/"} variant="primary">
              Get Started
            </.button>
          </li>
        </ul>
      </div>
    </header>

    <main class="px-4 py-20 sm:px-6 lg:px-8">
      <div class="mx-auto max-w-2xl space-y-4">
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Renders the ripper app layout with status bar.
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  slot :inner_block, required: true

  def ripper_app(assigns) do
    ~H"""
    <div class="flex flex-col h-dvh overflow-hidden">
      <header class="border-b border-base-300/70 bg-base-100/90 px-4 backdrop-blur sm:px-6 lg:px-8 flex-none">
        <div class="navbar min-h-20 gap-3 px-0">
          <div class="flex-1">
            <.link navigate={~p"/ripper"} class="flex-1 flex w-fit items-center gap-3">
              <img src={~p"/images/jack-logo.png"} width="64" height="64" class="rounded-full" />
              <div class="space-y-0.5">
                <span class="block text-lg font-semibold tracking-tight text-base-content">
                  Jack
                </span>
                <span class="block text-xs font-medium uppercase tracking-[0.22em] text-base-content/45">
                  Disc Ripper
                </span>
              </div>
            </.link>
          </div>
          <div class="flex-none">
            <div class="flex items-center gap-3 sm:gap-4">
              <%= if @current_scope do %>
                <nav class="flex items-center gap-1">
                  <% current_path_val = current_path(assigns) %>
                  <.link
                    navigate={~p"/ripper"}
                    class={[
                      "px-3 py-2 rounded-lg text-sm font-medium transition-all duration-200",
                      if(current_path_val == "/ripper",
                        do: "bg-primary/10 text-primary border border-primary/20",
                        else: "text-base-content/70 hover:text-base-content hover:bg-base-200"
                      )
                    ]}
                  >
                    <.icon name="hero-circle-stack" class="size-4 sm:mr-2" />
                    <span class="hidden sm:inline">Drives</span>
                  </.link>
                  <.link
                    navigate={~p"/rips"}
                    class={[
                      "px-3 py-2 rounded-lg text-sm font-medium transition-all duration-200",
                      if(current_path_val && String.starts_with?(current_path_val, "/rips"),
                        do: "bg-primary/10 text-primary border border-primary/20",
                        else: "text-base-content/70 hover:text-base-content hover:bg-base-200"
                      )
                    ]}
                  >
                    <.icon name="hero-film" class="size-4 sm:mr-2" />
                    <span class="hidden sm:inline">Jobs</span>
                  </.link>
                </nav>
              <% end %>

              <.theme_toggle />

              <div class="flex items-center gap-2">
                <%= if @current_scope do %>
                  <div class="hidden sm:block text-sm text-base-content/70 px-2">
                    {@current_scope.user.email}
                  </div>
                  <.link
                    href={~p"/users/settings"}
                    class="px-3 py-2 rounded-lg text-sm font-medium text-base-content/70 hover:text-base-content hover:bg-base-200 transition-all duration-200"
                  >
                    Settings
                  </.link>
                  <.link
                    href={~p"/users/log-out"}
                    method="delete"
                    class="px-3 py-2 rounded-lg text-sm font-medium text-base-content/70 hover:text-base-content hover:bg-base-200 transition-all duration-200"
                  >
                    Log out
                  </.link>
                <% else %>
                  <.link
                    href={~p"/users/register"}
                    class="px-3 py-2 rounded-lg text-sm font-medium text-base-content/70 hover:text-base-content hover:bg-base-200 transition-all duration-200"
                  >
                    Register
                  </.link>
                  <.link
                    href={~p"/users/log-in"}
                    class="px-3 py-2 rounded-lg text-sm font-medium text-base-content/70 hover:text-base-content hover:bg-base-200 transition-all duration-200"
                  >
                    Log in
                  </.link>
                <% end %>
              </div>
            </div>
          </div>
        </div>
      </header>

      <main class="px-4 sm:px-6 lg:px-8 py-8 flex-1 overflow-y-auto">
        <div class="mx-auto max-w-4xl">
          {render_slot(@inner_block)}
        </div>
      </main>

      <.live_component module={JackWeb.Components.StatusBar} id="status-bar" />

      <.live_component
        module={JackWeb.Components.CancelJobModal}
        id="cancel-job-modal"
        job_id={
          if assigns[:show_cancel_modal], do: Map.get(assigns[:show_cancel_modal], :job_id), else: nil
        }
        disc_name={
          if assigns[:show_cancel_modal],
            do: Map.get(assigns[:show_cancel_modal], :disc_name),
            else: nil
        }
        show={assigns[:show_cancel_modal] != nil}
      />

      <.flash_group flash={@flash} />
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end

  defp current_path(assigns) do
    assigns[:current_path] || (assigns[:uri] && URI.parse(assigns.uri).path)
  end
end
