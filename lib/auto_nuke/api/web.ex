defmodule AutoNuke.API.Web do
  use Memoize
  require Logger

  defmodule ResponseError do
    defexception [:operation, :key, :status]

    @impl true
    def message(%{operation: operation, key: key, status: status}) do
      "Nucleares API #{operation} for #{key} failed with HTTP #{status} after retries"
    end
  end

  @config_key :api_web_config

  def set_config(config), do: Process.put(@config_key, config)
  defp get_config, do: Process.get(@config_key, :default)

  defp api_url do
    case System.fetch_env("NUKE_URL") do
      {:ok, url} -> url
      :error -> Application.fetch_env!(:auto_nuke, :api_url)
    end
  end

  defp req_new, do: get_config() |> req_new()

  defp req_new(:default) do
    Req.new(
      base_url: api_url(),
      max_retries: 2,
      retry_delay: fn _ -> 500 end,
      connect_options: [
        timeout: 500,
        transport_opts: [inet6: true]
      ]
    )
  end

  defp req_new(:fast) do
    Req.new(
      base_url: api_url(),
      max_retries: 2,
      retry_delay: fn _ -> 100 end,
      connect_options: [
        timeout: 100,
        transport_opts: [inet6: true]
      ]
    )
  end

  defp req_new(:ping) do
    Req.new(
      base_url: api_url(),
      max_retries: 4,
      retry_delay: fn _ -> 1000 end,
      retry_log_level: false,
      connect_options: [
        timeout: 1000,
        transport_opts: [inet6: true]
      ]
    )
  end

  def get(key) do
    req_new()
    |> Req.get!(url: "/", params: [variable: key])
    |> response_body(:get, key)
  end

  def put(key, value) do
    req_new()
    |> Req.post!(url: "/", params: [variable: key, value: value], body: "")
    |> then(fn
      %Req.Response{status: 200} ->
        :ok

      %Req.Response{status: status} ->
        raise_response_error(:put, key, status)
    end)
  end

  @doc false
  def response_body(%Req.Response{status: 200, body: body}, _operation, _key), do: body

  def response_body(%Req.Response{status: status}, operation, key),
    do: raise_response_error(operation, key, status)

  defp raise_response_error(operation, key, status) do
    Logger.warning(
      "Nucleares API #{operation} for #{key} failed with HTTP #{status} after retries"
    )

    raise ResponseError, operation: operation, key: key, status: status
  end

  alias Req.TransportError, as: RTE

  def ping do
    req_new(:ping)
    |> Req.get(url: "/", params: [variable: "CORE_TEMP"])
    |> then(fn
      {:ok, %Req.Response{status: 200}} -> :ok
      {:ok, %Req.Response{status: status}} -> {:error, "Unexpected HTTP status #{status}."}
      {:error, %RTE{reason: :timeout}} -> {:error, "Timeout."}
      {:error, %RTE{reason: :ehostunreach}} -> {:error, "Host is unreachable."}
      {:error, %RTE{reason: :ehostdown}} -> {:error, "Host is down."}
      {:error, %RTE{reason: :econnrefused}} -> {:error, "Connection refused."}
    end)
  end
end
