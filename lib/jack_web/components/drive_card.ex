defmodule JackWeb.Components.DriveCard do
  @moduledoc false
  use JackWeb, :html
  use JackWeb.CoreComponents

  attr :name, :string, required: true
  attr :device, :string, required: true
  attr :index, :integer, required: true
  attr :status, :atom, values: ~w(empty open closed loading not_attached)a, required: true
  attr :disc, Jack.Ripper.State.Disc, required: false, default: nil
  attr :loading?, :boolean, default: false

  def drive_card(assigns) do
    ~H"""
    <div class="card card-border bg-base-200 shadow-sm relative">
      <div class={"mask rounded-lg absolute w-full h-full bg-base-200/20 backdrop-blur-xs  backdrop-contrast-80 backdrop-saturate-30 z-100 transition-all " <> if(@loading?, do: "", else: "hidden"  )} />
      <div class="card-body">
        <.disc_info disc={@disc} />
        <.drive_info name={@name} status={@status} device={@device} index={@index} />
        <div class="card-actions justify-end">
          <.button
            :if={(@status == :closed and @disc) && @disc.name != ""}
            disabled={@loading?}
            color={:primary}
            variant={:soft}
            icon_right="hero-chevron-right"
            navigate={~p"/ripper/#{@index}"}
          >
            Get Info
          </.button>
        </div>
      </div>
    </div>
    """
  end

  defp disc_info(%{disc: %{name: ""}} = assigns) do
    ~H"""
    <h2 class="card-title font-sans font-normal text-base-content/70">
      "No Disc"
    </h2>
    """
  end

  defp disc_info(%{disc: nil} = assigns) do
    ~H"""
    <h2 class="card-title font-sans font-normal text-base-content/70">
      "No Disc"
    </h2>
    """
  end

  defp disc_info(assigns) do
    ~H"""
    <h2 class="card-title font-normal text-primary text-xl mt-0 pt-0 leading-none">
      {@disc.name}
      <.badge variant={disc_type_variant(@disc.disc_type)} class="font-sans">
        {@disc.disc_type}
      </.badge>
    </h2>
    """
  end

  defp drive_info(assigns) do
    ~H"""
    <span class="flex flex-row gap-4 items-center">
      {@name}
      <.badge variant={:neutral}>{@status}</.badge>
      <.badge variant={:primary}>{@device}</.badge>
    </span>
    """
  end

  defp disc_type_variant(:blu_ray), do: :primary
  defp disc_type_variant(:dvd), do: :secondary
  defp disc_type_variant(:cd), do: :accent
  defp disc_type_variant(:unknown), do: :neutral
end
