ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Jack.Repo, :manual)

Mox.defmock(Jack.Ripper.ProcessMock, for: Jack.Ripper.ProcessAPI)
Application.put_env(:jack, :ripper_process, Jack.Ripper.ProcessMock)

Mox.defmock(Jack.Ripper.ProcessRunnerMock, for: Jack.Ripper.ProcessRunner)
Application.put_env(:jack, :ripper_process_runner, Jack.Ripper.ProcessRunnerMock)

Mox.defmock(Jack.Ripper.CommandRunnerMock, for: Jack.Ripper.CommandRunner)
Application.put_env(:jack, :ripper_command_runner, Jack.Ripper.CommandRunnerMock)

Mox.defmock(Jack.MediaIdentity.OmdbMock, for: Jack.MediaIdentity.Provider)
Mox.defmock(Jack.MediaIdentity.TmdbMock, for: Jack.MediaIdentity.Provider)
Mox.defmock(Jack.MediaIdentity.TvdbMock, for: Jack.MediaIdentity.Provider)

Application.put_env(:jack, :media_identity_providers, [
  Jack.MediaIdentity.OmdbMock,
  Jack.MediaIdentity.TmdbMock,
  Jack.MediaIdentity.TvdbMock
])
