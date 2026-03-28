ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Jack.Repo, :manual)

Mox.defmock(Jack.Ripper.ProcessMock, for: Jack.Ripper.ProcessAPI)
Application.put_env(:jack, :ripper_process, Jack.Ripper.ProcessMock)
