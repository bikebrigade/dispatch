defmodule BikeBrigadeWeb.DeliveryLive.Show do
  use BikeBrigadeWeb, {:live_view, layout: :public}

  alias BikeBrigade.Delivery
  alias BikeBrigadeWeb.CampaignHelpers
  import BikeBrigadeWeb.DeliveryHelpers
  import BikeBrigade.Utils, only: [humanized_task_count: 1]

  alias BikeBrigadeWeb.DeliveryExpiredError

  @check_expiry Mix.env() == :prod

  @impl Phoenix.LiveView
  def mount(%{"token" => token}, _session, socket) do
    %{
      campaign: campaign,
      rider: rider,
      pickup_window: pickup_window,
      backup_rider: backup_rider
    } = Delivery.get_campaign_rider!(token)

    # TODO this is hacky but will go away

    rider = %{rider | pickup_window: pickup_window}

    campaign_date = CampaignHelpers.campaign_date(campaign)

    if @check_expiry && Date.diff(Date.utc_today(), campaign.delivery_start) > 5 do
      raise DeliveryExpiredError
    end

    # Subscribe to delivery topic to receive real-time task updates
    if connected?(socket) do
      Delivery.subscribe()
    end

    {:ok,
     socket
     |> assign(:campaign_rider_token, token)
     |> assign(:campaign, campaign)
     |> assign(:campaign_date, campaign_date)
     |> assign(:page_title, "#{campaign_name(campaign)} - #{campaign_date}")
     |> assign(:rider, rider)
     |> assign(:backup_rider, backup_rider)
     |> assign(:active_note_task_id, nil)
     |> assign(:note_text, "")
     |> assign(:selfie_error, nil)
     |> assign(:selfie_failed, false)
     |> allow_upload(:selfie,
       # Extensions too: some browsers report an empty MIME type for HEIC
       accept:
         ~w(image/jpeg image/png image/webp image/heic image/heif .jpg .jpeg .png .webp .heic .heif),
       max_entries: 1,
       max_file_size: 20_000_000,
       auto_upload: true,
       # Save the selfie as soon as it's picked, without an upload button
       progress: &handle_selfie_progress/3
     )}
  end

  @impl Phoenix.LiveView
  def handle_event("validate_selfie", _params, socket) do
    {:noreply, assign(socket, selfie_error: nil, selfie_failed: false)}
  end

  def handle_event("cancel_selfie", %{"ref" => ref}, socket) do
    {:noreply,
     socket |> cancel_upload(:selfie, ref) |> assign(selfie_error: nil, selfie_failed: false)}
  end

  def handle_event("retry_selfie", _params, socket) do
    {:noreply, save_selfie(socket)}
  end

  @impl Phoenix.LiveView
  def handle_event("toggle_note_form", %{"task-id" => task_id}, socket) do
    task_id = String.to_integer(task_id)

    active_task_id =
      if socket.assigns.active_note_task_id == task_id do
        nil
      else
        task_id
      end

    {:noreply,
     socket
     |> assign(:active_note_task_id, active_task_id)
     |> assign(:note_text, "")}
  end

  @impl Phoenix.LiveView
  def handle_event("update_note", %{"note" => note}, socket) do
    {:noreply, assign(socket, :note_text, note)}
  end

  @impl Phoenix.LiveView
  def handle_event("submit_note", %{"task_id" => task_id, "note" => note}, socket) do
    task_id = String.to_integer(task_id)

    case Delivery.create_delivery_note(%{
           note: note,
           rider_id: socket.assigns.rider.id,
           task_id: task_id
         }) do
      {:ok, _delivery_note} ->
        {:noreply,
         socket
         |> assign(:active_note_task_id, nil)
         |> assign(:note_text, "")
         |> put_flash(:info, "Note submitted")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Failed to submit note")}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("mark_complete", %{"task-id" => task_id}, socket) do
    task_id = String.to_integer(task_id)

    case Delivery.mark_task_complete_by_rider(task_id, socket.assigns.rider.id) do
      {:ok, _updated_task} ->
        {:noreply, put_flash(socket, :info, "Delivery marked as completed")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, reason)}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("complete_delivery", _params, socket) do
    displayed_task_ids = Enum.map(socket.assigns.rider.assigned_tasks, & &1.id)

    {:ok, _tasks} =
      Delivery.mark_campaign_tasks_complete_by_rider(
        socket.assigns.campaign.id,
        socket.assigns.rider.id,
        displayed_task_ids
      )

    socket = refresh_rider_tasks(socket)
    {:noreply, put_flash(socket, :info, "Deliveries marked as completed")}
  end

  @impl Phoenix.LiveView
  def handle_info({event, %Delivery.Task{} = task}, socket)
      when event in [:task_created, :task_updated, :task_deleted] do
    belongs_to_campaign? = task.campaign_id == socket.assigns.campaign.id
    currently_displayed? = Enum.any?(socket.assigns.rider.assigned_tasks, &(&1.id == task.id))

    if belongs_to_campaign? or currently_displayed? do
      {:noreply, refresh_rider_tasks(socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_msg, socket) do
    {:noreply, socket}
  end

  defp handle_selfie_progress(:selfie, entry, socket) do
    {_completed, in_progress} = uploaded_entries(socket, :selfie)

    # Wait for every photo, and skip saving when the selection itself is invalid
    if entry.done? and in_progress == [] and upload_errors(socket.assigns.uploads.selfie) == [] do
      {:noreply, save_selfie(socket)}
    else
      {:noreply, socket}
    end
  end

  defp save_selfie(socket) do
    results =
      consume_uploaded_entries(socket, :selfie, fn %{path: path}, _entry ->
        case BikeBrigade.Selfies.upload(path, socket.assigns.rider, socket.assigns.campaign) do
          {:ok, _file} -> {:ok, :uploaded}
          # Retrying won't turn it into a photo, so drop the entry
          {:error, :unsupported_format} -> {:ok, :unsupported_format}
          # Keep the photo so the rider can retry without retaking it
          {:error, _reason} -> {:postpone, :failed}
        end
      end)

    case results do
      [:uploaded] ->
        socket
        |> assign(selfie_error: nil, selfie_failed: false)
        |> put_flash(:info, "Selfie uploaded. Thank you!")

      [:unsupported_format] ->
        assign(socket,
          selfie_error:
            "That file isn't a supported photo. Please choose a JPEG, PNG, WebP, or HEIC photo.",
          selfie_failed: false
        )

      [] ->
        socket

      _ ->
        assign(socket,
          selfie_error: "Couldn't upload your selfie. Please try again.",
          selfie_failed: true
        )
    end
  end

  defp selfie_upload_error(:too_large), do: "Photo must be smaller than 20 MB."
  defp selfie_upload_error(:too_many_files), do: "Please choose one photo."
  defp selfie_upload_error(:not_accepted), do: "Choose a JPEG, PNG, WebP, or HEIC photo."
  defp selfie_upload_error(_), do: "Couldn't load this photo. Please choose it again."

  defp selfie_error_id(error), do: "selfie-error-#{error}"
  defp selfie_error_id(entry, error), do: "selfie-entry-error-#{entry.ref}-#{error}"

  defp selfie_error_ids(upload) do
    Enum.map(upload_errors(upload), &selfie_error_id/1) ++
      for entry <- upload.entries,
          error <- upload_errors(upload, entry),
          do: selfie_error_id(entry, error)
  end

  defp selfie_describedby(upload) do
    case selfie_error_ids(upload) do
      [] -> nil
      ids -> Enum.join(ids, " ")
    end
  end

  defp refresh_rider_tasks(socket) do
    %{rider: rider, pickup_window: pickup_window} =
      Delivery.get_campaign_rider!(socket.assigns.campaign_rider_token)

    assign(socket, :rider, %{rider | pickup_window: pickup_window})
  end
end
