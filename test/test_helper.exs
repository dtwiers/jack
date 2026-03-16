ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Jack.Repo, :manual)

Mox.defmock(Jack.Makemkvcon.ExecutorMock, for: Jack.Makemkvcon.Executor)
Application.put_env(:jack, :makemkvcon_executor, Jack.Makemkvcon.ExecutorMock)

Mox.set_mox_global()
