defmodule Jack.Makemkvcon.AttributesTest do
  use Jack.DataCase, async: true

  alias Jack.Makemkvcon.Attributes

  describe "disc_attribute_name/1" do
    test "returns attribute name for known IDs" do
      assert Attributes.disc_attribute_name(1) == :disc_type
      assert Attributes.disc_attribute_name(2) == :disc_name
      assert Attributes.disc_attribute_name(32) == :volume_name
    end

    test "returns ID for unknown attributes" do
      assert Attributes.disc_attribute_name(999) == 999
    end
  end

  describe "title_attribute_name/1" do
    test "returns attribute name for known IDs" do
      assert Attributes.title_attribute_name(2) == :name
      assert Attributes.title_attribute_name(9) == :duration
      assert Attributes.title_attribute_name(11) == :size_bytes
      assert Attributes.title_attribute_name(26) == :segment_map
    end

    test "returns ID for unknown attributes" do
      assert Attributes.title_attribute_name(999) == 999
    end
  end

  describe "stream_attribute_name/1" do
    test "returns attribute name for known IDs" do
      assert Attributes.stream_attribute_name(1) == :track_type
      assert Attributes.stream_attribute_name(5) == :codec_id
      assert Attributes.stream_attribute_name(6) == :codec_name
    end

    test "returns ID for unknown attributes" do
      assert Attributes.stream_attribute_name(999) == 999
    end
  end

  describe "track_type/1" do
    test "returns track type for known codes" do
      assert Attributes.track_type(6201) == :video
      assert Attributes.track_type(6202) == :audio
      assert Attributes.track_type(6203) == :subtitles
    end

    test "returns code for unknown types" do
      assert Attributes.track_type(9999) == 9999
    end
  end

  describe "attribute maps" do
    test "disc_attributes returns map" do
      attrs = Attributes.disc_attributes()

      assert is_map(attrs)
      assert Map.has_key?(attrs, 1)
      assert Map.has_key?(attrs, 2)
    end

    test "title_attributes returns map" do
      attrs = Attributes.title_attributes()

      assert is_map(attrs)
      assert Map.has_key?(attrs, 2)
      assert Map.has_key?(attrs, 11)
    end

    test "stream_attributes returns map" do
      attrs = Attributes.stream_attributes()

      assert is_map(attrs)
      assert Map.has_key?(attrs, 1)
      assert Map.has_key?(attrs, 5)
    end

    test "track_types returns map" do
      types = Attributes.track_types()

      assert is_map(types)
      assert Map.has_key?(types, 6201)
      assert Map.has_key?(types, 6202)
    end
  end
end
