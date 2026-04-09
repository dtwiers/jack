defmodule JackWeb.CoreComponents do
  @moduledoc """
  Provides core UI components.

  At first glance, this module may seem daunting, but its goal is to provide
  core building blocks for your application, such as tables, forms, and
  inputs. The components consist mostly of markup and are well-documented
  with doc strings and declarative assigns. You may customize and style
  them in any way you want, based on your application growth and needs.

  The foundation for styling is Tailwind CSS, a utility-first CSS framework,
  augmented with daisyUI, a Tailwind CSS plugin that provides UI components
  and themes. Here are useful references:

    * [daisyUI](https://daisyui.com/docs/intro/) - a good place to get
      started and see the available components.

    * [Tailwind CSS](https://tailwindcss.com) - the foundational framework
      we build on. You will use it for layout, sizing, flexbox, grid, and
      spacing.

    * [Heroicons](https://heroicons.com) - see `icon/1` for usage.

    * [Phoenix.Component](https://hexdocs.pm/phoenix_live_view/Phoenix.Component.html) -
      the component system used by Phoenix. Some components, such as `<.link>`
      and `<.form>`, are defined there.

  """

  defmacro __using__(_opts) do
    module_files =
      Path.wildcard(Path.join(__DIR__, "core/*.ex"))
      |> Enum.map(fn path ->
        File.stream!(path)
        |> Enum.take(1)
      end)
      |> List.flatten()
      |> Enum.map(fn modline ->
        modline
        |> String.replace_leading("defmodule ", "")
        |> String.replace_trailing(" do\n", "")
        |> Code.string_to_quoted!()
      end)
      |> Enum.map(fn mod ->
        quote do
          import unquote(mod)
        end
      end)

    quote do
      (unquote_splicing(module_files))
    end
  end
end
