defmodule JackWeb.UserLive.Settings do
  use JackWeb, :live_view

  on_mount {JackWeb.UserAuth, :require_sudo_mode}

  alias Jack.Accounts
  alias Jack.MediaIdentity.ProviderKeys

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      socket={@socket}
      current_path={@current_path}
    >
      <div class="text-center">
        <.header>
          Account Settings
          <:subtitle>Manage your account email address and password settings</:subtitle>
        </.header>
      </div>

      <.form for={@email_form} id="email_form" phx-submit="update_email" phx-change="validate_email">
        <.input
          field={@email_form[:email]}
          type="email"
          label="Email"
          autocomplete="username"
          required
        />
        <.button color={:primary} phx-disable-with="Changing...">Change Email</.button>
      </.form>

      <div class="divider" />

      <.form
        for={@password_form}
        id="password_form"
        action={~p"/users/update-password"}
        method="post"
        phx-change="validate_password"
        phx-submit="update_password"
        phx-trigger-action={@trigger_submit}
      >
        <input
          name={@password_form[:email].name}
          type="hidden"
          id="hidden_user_email"
          autocomplete="username"
          value={@current_email}
        />
        <.input
          field={@password_form[:password]}
          type="password"
          label="New password"
          autocomplete="new-password"
          required
        />
        <.input
          field={@password_form[:password_confirmation]}
          type="password"
          label="Confirm new password"
          autocomplete="new-password"
        />
        <.button variant={:default} color={:primary} phx-disable-with="Saving...">
          Save Password
        </.button>
      </.form>

      <div class="divider" />

      <section class="rounded-xl border border-base-300 bg-base-100 p-5 shadow-sm">
        <div class="mb-5">
          <h2 class="text-lg font-semibold">Media Identity API Keys</h2>
          <p class="text-sm text-base-content/70">
            Stored globally for OMDb, TMDB, and TVDB searches. Leave a field blank to keep the existing key.
          </p>
        </div>

        <.form for={@api_keys_form} id="media_identity_api_keys_form" phx-submit="update_api_keys">
          <div class="grid gap-4 md:grid-cols-3">
            <div>
              <div class="mb-1 flex items-center justify-between gap-2">
                <span class="text-sm font-medium">OMDb</span>
                <span class={api_key_status_class(@api_key_statuses[:omdb])}>
                  {api_key_status_label(@api_key_statuses[:omdb])}
                </span>
              </div>
              <.input
                field={@api_keys_form[:omdb]}
                type="password"
                label="OMDb API key"
                autocomplete="off"
              />
              <label class="mt-2 flex items-center gap-2 text-sm text-base-content/70">
                <input
                  type="checkbox"
                  name="api_keys[clear_omdb]"
                  value="true"
                  class="checkbox checkbox-sm"
                /> Clear key
              </label>
            </div>

            <div>
              <div class="mb-1 flex items-center justify-between gap-2">
                <span class="text-sm font-medium">TMDB</span>
                <span class={api_key_status_class(@api_key_statuses[:tmdb])}>
                  {api_key_status_label(@api_key_statuses[:tmdb])}
                </span>
              </div>
              <.input
                field={@api_keys_form[:tmdb]}
                type="password"
                label="TMDB API key"
                autocomplete="off"
              />
              <label class="mt-2 flex items-center gap-2 text-sm text-base-content/70">
                <input
                  type="checkbox"
                  name="api_keys[clear_tmdb]"
                  value="true"
                  class="checkbox checkbox-sm"
                /> Clear key
              </label>
            </div>

            <div>
              <div class="mb-1 flex items-center justify-between gap-2">
                <span class="text-sm font-medium">TVDB</span>
                <span class={api_key_status_class(@api_key_statuses[:tvdb])}>
                  {api_key_status_label(@api_key_statuses[:tvdb])}
                </span>
              </div>
              <.input
                field={@api_keys_form[:tvdb]}
                type="password"
                label="TVDB API key"
                autocomplete="off"
              />
              <label class="mt-2 flex items-center gap-2 text-sm text-base-content/70">
                <input
                  type="checkbox"
                  name="api_keys[clear_tvdb]"
                  value="true"
                  class="checkbox checkbox-sm"
                /> Clear key
              </label>
            </div>
          </div>

          <.button class="mt-4" variant={:default} color={:primary} phx-disable-with="Saving...">
            Save API Keys
          </.button>
        </.form>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    socket =
      case Accounts.update_user_email(socket.assigns.current_scope.user, token) do
        {:ok, _user} ->
          put_flash(socket, :info, "Email changed successfully.")

        {:error, _} ->
          put_flash(socket, :error, "Email change link is invalid or it has expired.")
      end

    {:ok, push_navigate(socket, to: ~p"/users/settings")}
  end

  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user
    email_changeset = Accounts.change_user_email(user, %{}, validate_unique: false)
    password_changeset = Accounts.change_user_password(user, %{}, hash_password: false)

    socket =
      socket
      |> assign(:current_email, user.email)
      |> assign(:email_form, to_form(email_changeset))
      |> assign(:password_form, to_form(password_changeset))
      |> assign(:api_keys_form, api_keys_form())
      |> assign(:api_key_statuses, ProviderKeys.key_statuses())
      |> assign(:trigger_submit, false)

    {:ok, socket}
  end

  @impl true
  def handle_event("validate_email", params, socket) do
    %{"user" => user_params} = params

    email_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_email(user_params, validate_unique: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, email_form: email_form)}
  end

  def handle_event("update_email", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user
    true = Accounts.sudo_mode?(user)

    case Accounts.change_user_email(user, user_params) do
      %{valid?: true} = changeset ->
        Accounts.deliver_user_update_email_instructions(
          Ecto.Changeset.apply_action!(changeset, :insert),
          user.email,
          &url(~p"/users/settings/confirm-email/#{&1}")
        )

        info = "A link to confirm your email change has been sent to the new address."
        {:noreply, socket |> put_flash(:info, info)}

      changeset ->
        {:noreply, assign(socket, :email_form, to_form(changeset, action: :insert))}
    end
  end

  def handle_event("validate_password", params, socket) do
    %{"user" => user_params} = params

    password_form =
      socket.assigns.current_scope.user
      |> Accounts.change_user_password(user_params, hash_password: false)
      |> Map.put(:action, :validate)
      |> to_form()

    {:noreply, assign(socket, password_form: password_form)}
  end

  def handle_event("update_password", params, socket) do
    %{"user" => user_params} = params
    user = socket.assigns.current_scope.user
    true = Accounts.sudo_mode?(user)

    case Accounts.change_user_password(user, user_params) do
      %{valid?: true} = changeset ->
        {:noreply, assign(socket, trigger_submit: true, password_form: to_form(changeset))}

      changeset ->
        {:noreply, assign(socket, password_form: to_form(changeset, action: :insert))}
    end
  end

  def handle_event("update_api_keys", %{"api_keys" => api_key_params}, socket) do
    true = Accounts.sudo_mode?(socket.assigns.current_scope.user)

    case ProviderKeys.update_api_keys(api_key_params) do
      :ok ->
        {:noreply,
         socket
         |> assign(:api_keys_form, api_keys_form())
         |> assign(:api_key_statuses, ProviderKeys.key_statuses())
         |> put_flash(:info, "API keys updated")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not update API keys")}
    end
  end

  defp api_keys_form do
    to_form(%{"omdb" => "", "tmdb" => "", "tvdb" => ""}, as: :api_keys)
  end

  defp api_key_status_label(true), do: "Configured"
  defp api_key_status_label(_), do: "Not configured"

  defp api_key_status_class(true),
    do: "rounded-full bg-success/10 px-2 py-0.5 text-xs font-medium text-success"

  defp api_key_status_class(_),
    do: "rounded-full bg-base-300 px-2 py-0.5 text-xs font-medium text-base-content/60"
end
