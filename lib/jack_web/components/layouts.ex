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
  attr :socket, :any, required: true
  attr :current_path, :string, default: nil
  attr :max_width, :atom, values: [:default, :wide, :full], default: :default

  def app(assigns) do
    ~H"""
    <div class="flex flex-col h-dvh overflow-hidden">
      <header class="border-b border-base-300/70 bg-base-100/90 px-4 backdrop-blur sm:px-6 lg:px-8 flex-none">
        <div class="navbar min-h-20 gap-3 px-0">
          <div class="flex-1">
            <.link navigate={~p"/"} class="flex-1 flex w-fit items-center gap-3">
              <img src={~p"/images/jack-logo.png"} width="64" height="64" class="rounded-full" />
              <div class="space-y-0.5">
                <span class="block text-lg font-semibold tracking-tight text-base-content">
                  Jack
                </span>
                <span
                  id="app-console-label"
                  class="block text-xs font-medium uppercase tracking-[0.22em] text-base-content/45"
                >
                  {console_label(assigns)}
                </span>
              </div>
            </.link>
          </div>
          <div class="flex-none">
            <div class="flex items-center gap-3 sm:gap-4">
              <% signed_in? = signed_in?(@current_scope) %>
              <nav class="flex items-center gap-1">
                <.nav_link
                  navigate={~p"/"}
                  current_path={@current_path}
                  match={:exact}
                  icon="hero-home"
                >
                  Dashboard
                </.nav_link>
                <%= if signed_in? do %>
                  <.nav_link
                    navigate={~p"/ripper"}
                    current_path={@current_path}
                    match={:prefix}
                    icon="hero-circle-stack"
                  >
                    Ripper
                  </.nav_link>
                  <.nav_link
                    navigate={~p"/rips"}
                    current_path={@current_path}
                    match={:prefix}
                    icon="hero-film"
                  >
                    Rip Jobs
                  </.nav_link>
                <% end %>
              </nav>

              <.theme_toggle />

              <div class="flex items-center gap-2">
                <%= if signed_in? do %>
                  <div class="hidden xl:block text-sm text-base-content/70 px-2 max-w-52 truncate">
                    {@current_scope.user.email}
                  </div>
                  <.link
                    href={~p"/users/settings"}
                    class={nav_classes(active_path?(@current_path, "/users/settings", :prefix))}
                  >
                    <.icon name="hero-cog-6-tooth" class="size-4 sm:mr-2" />
                    <span class="hidden sm:inline">Settings</span>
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
                    class="hidden sm:inline-flex px-3 py-2 rounded-lg text-sm font-medium text-base-content/70 hover:text-base-content hover:bg-base-200 transition-all duration-200"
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

      <main class="px-4 sm:px-6 lg:px-8 py-2 flex-1 overflow-y-auto">
        <div class={["mx-auto", max_width_class(@max_width)]}>
          {render_slot(@inner_block)}
        </div>
      </main>

      <%= if signed_in? do %>
        {live_render(@socket, JackWeb.StatusBarLive,
          id: "status-bar",
          sticky: true,
          session: %{"current_scope" => @current_scope}
        )}
      <% end %>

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

  attr :navigate, :string, required: true
  attr :current_path, :string, default: nil
  attr :match, :atom, values: [:exact, :prefix], default: :exact
  attr :icon, :string, required: true
  slot :inner_block, required: true

  defp nav_link(assigns) do
    ~H"""
    <.link navigate={@navigate} class={nav_classes(active_path?(@current_path, @navigate, @match))}>
      <.icon name={@icon} class="size-4 sm:mr-2" />
      <span class="hidden sm:inline">{render_slot(@inner_block)}</span>
    </.link>
    """
  end

  defp nav_classes(true) do
    "inline-flex items-center px-3 py-2 rounded-lg text-sm font-medium transition-all duration-200 bg-primary/10 text-primary border border-primary/20"
  end

  defp nav_classes(false) do
    "inline-flex items-center px-3 py-2 rounded-lg text-sm font-medium transition-all duration-200 text-base-content/70 hover:text-base-content hover:bg-base-200"
  end

  defp active_path?(path, target, :exact), do: path == target

  defp active_path?(path, target, :prefix) when is_binary(path),
    do: String.starts_with?(path, target)

  defp active_path?(_, _, _), do: false

  defp console_label(assigns) do
    path = current_path(assigns) || ""

    cond do
      String.starts_with?(path, "/ripper") || String.starts_with?(path, "/rips") ->
        "Ripping Console"

      String.starts_with?(path, "/encode") || String.starts_with?(path, "/encoder") ->
        "Encoding Console"

      true ->
        "Media Console"
    end
  end

  defp max_width_class(:default), do: "max-w-4xl"
  defp max_width_class(:wide), do: "max-w-7xl"
  defp max_width_class(:full), do: "max-w-none"

  defp signed_in?(%{user: user}) when not is_nil(user), do: true
  defp signed_in?(_), do: false
end
