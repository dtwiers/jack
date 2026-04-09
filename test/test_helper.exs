ExUnit.configure(exclude: [:skip])
ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Jack.Repo, :manual)

Mox.defmock(Jack.Ripper.ProcessMock, for: Jack.Ripper.ProcessAPI)
Application.put_env(:jack, :ripper_process, Jack.Ripper.ProcessMock)

Mox.defmock(Jack.Ripper.ProcessRunnerMock, for: Jack.Ripper.ProcessRunner)
Application.put_env(:jack, :ripper_process_runner, Jack.Ripper.ProcessRunnerMock)
