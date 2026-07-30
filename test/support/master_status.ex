defmodule Jack.TestSupport.MasterStatus do
  @moduledoc false

  alias Jack.MasterStatus

  def setup_isolated_master_status do
    restart_master_status!()
    ExUnit.Callbacks.on_exit(&restart_master_status!/0)
    :ok
  end

  def restart_master_status! do
    :ok = Supervisor.terminate_child(Jack.Supervisor, MasterStatus)
    {:ok, _pid} = Supervisor.restart_child(Jack.Supervisor, MasterStatus)
    %MasterStatus{} = state = MasterStatus.get_state()
    true = state == %MasterStatus{}
    :ok
  end
end
