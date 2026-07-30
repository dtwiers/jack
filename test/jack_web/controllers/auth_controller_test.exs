defmodule JackWeb.AuthControllerTest do
  use JackWeb.ConnCase, async: true

  import Jack.AccountsFixtures

  describe "find_or_create_user/1" do
    test "creates new user with email from userinfo" do
      email = "test@example.com"

      user = Jack.AuthController.find_or_create_user(%{"email" => email})

      assert user.email == String.downcase(email)
      assert user.confirmed_at

      Jack.Repo.delete!(user)
    end

    test "returns existing user when email matches" do
      existing_user = user_fixture()

      user = Jack.AuthController.find_or_create_user(%{"email" => existing_user.email})

      assert user.id == existing_user.id

      Jack.Repo.delete!(existing_user)
    end

    test "raises when email is missing" do
      assert_raise RuntimeError, ~r/OIDC user info missing email/, fn ->
        Jack.AuthController.find_or_create_user(%{"sub" => "12345"})
      end
    end

    test "normalizes email to lowercase" do
      email = "Test.User@Example.COM"

      user = Jack.AuthController.find_or_create_user(%{"email" => email})

      assert user.email == String.downcase(email)

      Jack.Repo.delete!(user)
    end
  end
end
