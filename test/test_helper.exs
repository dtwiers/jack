ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Jack.Repo, :manual)

# Mox.defmock(Jack.Makemkvcon.ExecutorMock, for: Jack.Makemkvcon.Executor)
# Application.put_env(:jack, :makemkvcon_executor, Jack.Makemkvcon.ExecutorMock)

Mox.defmock(Jack.Ripper.ProcessMock, for: Jack.Ripper.ProcessAPI)
Application.put_env(:jack, :ripper_process, Jack.Ripper.ProcessMock)
