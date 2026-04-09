defmodule JackWeb.ShowAndTellLive do
  use JackWeb, :live_view

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.card>
        <:title>
          <h2>Progress</h2>
        </:title>
        <.progress />
        <.progress value={5} color={:primary} />
        <.progress value={10} color={:secondary} />
        <.progress value={15} color={:accent} />
        <.progress value={20} color={:neutral} />
        <.progress value={25} color={:info} />
        <.progress value={30} color={:success} />
        <.progress value={35} color={:warning} />
        <.progress value={40} color={:error} />
      </.card>

      <.card>
        <:title>
          <h2>Spinners</h2>
        </:title>
        <div class="grid grid-cols-4 grid-flow-row-dense gap-4">
          <%= for color <- ~w(primary secondary accent neutral info success warning error)a do %>
            <div class="color-container col-span-1">
              <h3 class="w-20"><span class="text-lg">{inspect(color)}</span></h3>
              <div
                :for={variant <- ~w(spinner dots ring ball bars infinity)a}
                class="flex flex-row gap-1"
              >
                <div
                  :for={size <- ~w(xs sm md lg xl)a}
                  class="tooltip"
                  data-tip={"<.spinner variant={#{inspect(variant)}} color={#{inspect(color)}} size={#{inspect(size)}}"}
                >
                  <.spinner
                    variant={variant}
                    color={color}
                    size={size}
                    name={"<.spinner variant={#{inspect(variant)}} color={#{inspect(color)}} size={#{inspect(size)}}"}
                  />
                </div>
              </div>
            </div>
          <% end %>
        </div>
      </.card>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket}
  end
end
