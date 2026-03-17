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
        <a href="/" class="flex-1 flex w-fit items-center gap-2">
          <img src={~p"/images/logo.svg"} width="36" />
          <span class="text-sm font-semibold">v{Application.spec(:phoenix, :vsn)}</span>
        </a>
      </div>
      <div class="flex-none">
        <ul class="flex flex-column px-1 space-x-4 items-center">
          <li>
            <a href="https://phoenixframework.org/" class="btn btn-ghost">Website</a>
          </li>
          <li>
            <a href="https://github.com/phoenixframework/phoenix" class="btn btn-ghost">GitHub</a>
          </li>
          <li>
            <.theme_toggle />
          </li>
          <li>
            <a href="https://hexdocs.pm/phoenix/overview.html" class="btn btn-primary">
              Get Started <span aria-hidden="true">&rarr;</span>
            </a>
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
    <header class="border-b border-base-300/70 bg-base-100/90 px-4 backdrop-blur sm:px-6 lg:px-8">
      <div class="navbar min-h-20 gap-3 px-0">
        <div class="flex-1">
          <.link navigate={~p"/ripper"} class="flex-1 flex w-fit items-center gap-2">
            <img src={~p"/images/logo.svg"} width="36" />
            <div class="space-y-0.5">
              <span class="block text-sm font-semibold uppercase tracking-[0.22em] text-base-content/45">
                Jack
              </span>
              <span class="block text-base font-semibold tracking-tight text-base-content">
                Disc Ripper
              </span>
            </div>
          </.link>
        </div>
        <div class="flex-none">
          <div class="flex items-center gap-2 sm:gap-3">
            <nav class="flex items-center gap-1 rounded-full border border-base-300 bg-base-200/70 p-1">
              <.link
                navigate={~p"/ripper"}
                class={nav_link_classes(current_path(assigns), "/ripper", false)}
              >
                <.icon name="hero-circle-stack" class="size-4" />
                <span class="hidden sm:inline">Drives</span>
              </.link>
              <.link
                navigate={~p"/rips"}
                class={nav_link_classes(current_path(assigns), "/rips", true)}
              >
                <.icon name="hero-film" class="size-4" />
                <span class="hidden sm:inline">Jobs</span>
              </.link>
            </nav>
            <.theme_toggle />
          </div>
        </div>
      </div>
    </header>

    <main class="px-4 sm:px-6 lg:px-8 pb-24">
      <div class="mx-auto max-w-4xl space-y-4">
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

  defp nav_link_classes(current_path, target_path, exact_match?) do
    active? =
      if exact_match? do
        current_path == target_path
      else
        is_binary(current_path) and String.starts_with?(current_path, target_path)
      end

    base_classes =
      "inline-flex items-center gap-2 rounded-full px-3 py-2 text-sm font-medium transition duration-200"

    if active? do
      base_classes <> " bg-base-100 text-base-content shadow-sm"
    else
      base_classes <> " text-base-content/65 hover:bg-base-100/80 hover:text-base-content"
    end
  end
end
