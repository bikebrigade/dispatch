defmodule BikeBrigade.Delivery do
  import Ecto.Query, warn: false
  alias BikeBrigade.Repo

  alias BikeBrigade.LocalizedDateTime

  import Geo.PostGIS, only: [st_distance: 2]
  alias BikeBrigade.Riders.Rider

  alias BikeBrigade.History
  alias BikeBrigade.Messaging
  alias BikeBrigade.Messaging.Slack
  alias BikeBrigade.Delivery.{Task, CampaignRider}

  import BikeBrigade.Utils, only: [task_count: 1, humanized_task_count: 1]

  import BikeBrigade.Riders.Helpers, only: [first_name: 1]

  # TODO this is for the details url. maybe move to a web/ module?
  use Phoenix.VerifiedRoutes, endpoint: BikeBrigadeWeb.Endpoint, router: BikeBrigadeWeb.Router

  @doc """
  Returns the list of tasks.

  ## Examples

      iex> list_tasks()
      [%Task{}, ...]

  """
  def list_tasks do
    Repo.all(Task, preload: [:campaigns])
  end

  @doc """
  Gets a single task.

  Raises `Ecto.NoResultsError` if the Task does not exist.

  ## Examples

      iex> get_task(123)
      %Task{}

      iex> get_task(456)
      nil

  """
  def get_task(id, opts \\ []) do
    preload =
      Keyword.get(opts, :preload, [
        :assigned_rider,
        [task_items: :item],
        :pickup_location,
        :dropoff_location
      ])

    from(t in Task,
      as: :task,
      where: t.id == ^id
    )
    |> task_load_location()
    |> Repo.one()
    |> Repo.preload(preload)
  end

  defp task_load_location(query) do
    query
    |> join(:inner, [task: t], pl in assoc(t, :pickup_location), as: :pickup_location)
    |> join(:inner, [task: t], dl in assoc(t, :dropoff_location), as: :dropoff_location)
    |> preload([pickup_location: pl, dropoff_location: dl],
      pickup_location: pl,
      dropoff_location: dl
    )
    |> select_merge([pickup_location: pl, dropoff_location: dl], %{
      delivery_distance: st_distance(pl.coords, dl.coords)
    })
  end

  @doc """
  Creates a task.

  ## Examples

      iex> create_task(%{field: value})
      {:ok, %Task{}}

      iex> create_task(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_task(attrs \\ %{}) do
    %Task{}
    |> Task.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a task.

  ## Examples

      iex> update_task(task, %{field: new_value})
      {:ok, %Task{}}

      iex> update_task(task, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_task(%Task{} = task, attrs, opts \\ []) do
    # TODO validate items unique index stuff
    task
    |> Task.changeset(attrs, opts)
    |> Repo.update()
    |> broadcast(:task_updated)
  end

  @doc """
  Mark a task as completed by a specific rider.

  Returns `{:ok, task}` in all valid cases:
  - Task is pending/picked_up → transitions to completed
  - Task is already completed → returns success (idempotent)

  Returns `{:error, reason}` for invalid cases:
  - Task not found
  - Task not assigned to the given rider
  - Task in failed/removed state
  """
  def mark_task_complete_by_rider(task_id, rider_id)
      when is_integer(task_id) and is_integer(rider_id) do
    # Attempt to update only if task is assigned to rider and in valid status
    updated_at = DateTime.utc_now()

    complete_task_query =
      from t in Task,
        where:
          t.id == ^task_id and
            t.assigned_rider_id == ^rider_id and
            t.delivery_status in [:pending, :picked_up],
        update: [set: [delivery_status: :completed, updated_at: ^updated_at]]

    Repo.transact(fn ->
      case Repo.update_all(complete_task_query, []) do
        {1, _} ->
          broadcast({:ok, get_task(task_id)}, :task_updated)

        {0, _} ->
          {:error, "Task not found"}

        {n, _} when n > 1 ->
          {:error,
           "Unable to update delivery. Please refresh the page and try again, or contact support if the issue persists."}
      end
    end)
  end

  @doc """
  Completes the displayed pending or picked-up tasks assigned to a rider in a campaign.
  Tasks outside the displayed IDs, in other campaigns, or assigned to other riders
  are left unchanged.
  """
  def mark_campaign_tasks_complete_by_rider(campaign_id, rider_id, displayed_task_ids)
      when is_integer(campaign_id) and is_integer(rider_id) and is_list(displayed_task_ids) do
    query =
      from t in Task,
        where:
          t.id in ^displayed_task_ids and t.campaign_id == ^campaign_id and
            t.assigned_rider_id == ^rider_id and
            t.delivery_status in [:pending, :picked_up],
        select: t.id

    # Update and fetch together so a failed fetch can't leave tasks completed
    # without a broadcast; broadcast only once the transaction has committed.
    with {:ok, tasks} <-
           Repo.transaction(fn ->
             {_count, task_ids} =
               Repo.update_all(query,
                 set: [delivery_status: :completed, updated_at: DateTime.utc_now()]
               )

             from(t in Task,
               where: t.id in ^task_ids,
               preload: [:assigned_rider, :pickup_location, :dropoff_location, task_items: :item]
             )
             |> Repo.all()
           end) do
      Enum.each(tasks, &broadcast({:ok, &1}, :task_updated))
      {:ok, tasks}
    end
  end

  @doc """
  Assign a task to a given rider (tracking the user that made the assignment)
  """

  def assign_task(%Task{} = task, rider_id, user_id, opts \\ []) when is_list(opts) do
    Repo.transaction(fn ->
      lock_campaign!(task.campaign_id)
      task = lock_task!(task.id)
      ensure_campaign_rider!(task.campaign_id, rider_id)
      do_assign_task(task, rider_id, user_id)
    end)
  end

  @doc """
  Atomically adds a rider to a campaign and claims an unassigned task.
  """
  def claim_task(%Task{} = task, campaign_rider_attrs, user_id)
      when is_map(campaign_rider_attrs) do
    Repo.transaction(fn ->
      lock_campaign!(task.campaign_id)

      campaign_rider =
        case create_campaign_rider(campaign_rider_attrs) do
          {:ok, campaign_rider} -> campaign_rider
          {:error, reason} -> Repo.rollback(reason)
        end

      if campaign_rider.campaign_id != task.campaign_id do
        Repo.rollback(:campaign_mismatch)
      end

      rider_id = campaign_rider.rider_id

      case lock_task!(task.id) do
        %Task{assigned_rider_id: nil} = task ->
          do_assign_task(task, rider_id, user_id)

        %Task{assigned_rider_id: ^rider_id} = task ->
          task

        %Task{} ->
          Repo.rollback(:already_assigned)
      end
    end)
  end

  @doc """
  Unassign a task (tracking the user that made the unassignment)
  """

  def unassign_task(%Task{assigned_rider_id: assigned_rider_id} = task, user_id, opts \\ [])
      when not is_nil(assigned_rider_id) and is_list(opts) do
    Repo.transaction(fn ->
      lock_campaign!(task.campaign_id)

      case lock_task!(task.id) do
        %Task{assigned_rider_id: ^assigned_rider_id} = task ->
          do_unassign_task(task, assigned_rider_id, user_id)

        %Task{assigned_rider_id: nil} ->
          Repo.rollback(:not_assigned)

        %Task{} ->
          Repo.rollback(:assignment_changed)
      end
    end)
  end

  @doc """
  Unassigns a rider's task and removes their regular campaign membership when
  they have no assignments left. Backup membership is preserved.
  """
  def cancel_task_signup(%Task{} = task, rider_id, user_id) do
    Repo.transaction(fn ->
      lock_campaign!(task.campaign_id)

      task =
        case lock_task!(task.id) do
          %Task{assigned_rider_id: ^rider_id} = task ->
            do_unassign_task(task, rider_id, user_id)

          %Task{assigned_rider_id: nil} = task ->
            task

          %Task{} ->
            Repo.rollback(:assignment_changed)
        end

      unless rider_assigned_to_campaign?(task.campaign_id, rider_id) do
        delete_regular_campaign_rider(task.campaign_id, rider_id)
      end

      task
    end)
  end

  defp do_assign_task(task, rider_id, user_id) do
    with {:ok, _log} <-
           History.create_task_assignment_log(%{
             task_id: task.id,
             rider_id: rider_id,
             user_id: user_id,
             action: :assigned
           }),
         {:ok, task} <-
           task
           |> Task.assignment_changeset(%{assigned_rider_id: rider_id})
           |> Repo.update()
           |> broadcast(:task_updated) do
      task
    else
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp do_unassign_task(task, rider_id, user_id) do
    with {:ok, _log} <-
           History.create_task_assignment_log(%{
             task_id: task.id,
             rider_id: rider_id,
             user_id: user_id,
             action: :unassigned
           }),
         {:ok, task} <-
           task
           |> Task.assignment_changeset(%{assigned_rider_id: nil})
           |> Repo.update()
           |> broadcast(:task_updated) do
      task
    else
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  @doc """
  Deletes a task.

  ## Examples

      iex> delete_task(task)
      {:ok, %Task{}}

      iex> delete_task(task)
      {:error, %Ecto.Changeset{}}

  """
  def delete_task(%Task{} = task) do
    Repo.delete(task)
    |> broadcast(:task_deleted)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking task changes.

  ## Examples

      iex> change_task(task)
      %Ecto.Changeset{data: %Task{}}

  """
  def change_task(%Task{} = task, attrs \\ %{}, opts \\ []) do
    Task.changeset(task, attrs, opts)
  end

  alias BikeBrigade.Delivery.Campaign

  def list_campaigns(opts \\ []) do
    preload = Keyword.get(opts, :preload, [:program])

    query =
      from c in Campaign,
        as: :campaign,
        inner_join: p in assoc(c, :program),
        as: :program,
        order_by: [desc: c.delivery_start],
        where: ^campaigns_filter(opts)

    Repo.all(query)
    |> Repo.preload(preload)
  end

  defp campaigns_filter(opts) do
    public = Keyword.get(opts, :public, nil)
    campaign_ids = Keyword.get(opts, :campaign_ids, nil)
    start_date = Keyword.get(opts, :start_date, nil)
    end_date = Keyword.get(opts, :end_date, nil)
    lead_id = Keyword.get(opts, :lead_id, nil)

    true
    |> filter_public(public)
    |> filter_campaign_ids(campaign_ids)
    |> filter_start_date(start_date)
    |> filter_end_date(end_date)
    |> filter_lead_id(lead_id)
  end

  defp filter_public(filter, nil), do: filter

  defp filter_public(filter, true) do
    dynamic([program: p], ^filter and p.public == true)
  end

  defp filter_public(filter, false) do
    dynamic([program: p], ^filter and p.public == false)
  end

  defp filter_campaign_ids(filter, nil), do: filter

  defp filter_campaign_ids(filter, campaign_ids) when is_list(campaign_ids) do
    dynamic([campaign: c], ^filter and c.id in ^campaign_ids)
  end

  defp filter_start_date(filter, nil), do: filter

  defp filter_start_date(filter, date) do
    date_time = LocalizedDateTime.new!(date, ~T[00:00:00])
    dynamic([campaign: c], ^filter and c.delivery_start >= ^date_time)
  end

  defp filter_lead_id(filter, nil), do: filter

  defp filter_lead_id(filter, lead_id) do
    dynamic([program: p], ^filter and p.lead_id == ^lead_id)
  end

  defp filter_end_date(filter, nil), do: filter

  defp filter_end_date(filter, date) do
    date_time = LocalizedDateTime.new!(date, ~T[23:59:59])
    dynamic([campaign: c], ^filter and c.delivery_start <= ^date_time)
  end

  @doc """
    Gets campaigns that are happening between now and 48 hours from now, and have unassigned tasks.
    Used on the rider's home page to let riders know about campaigns that could use the help.
  """
  def list_urgent_campaigns() do
    now = LocalizedDateTime.now()
    forty_eight_hours_from_now = DateTime.add(now, 48, :hour)

    query =
      from c in Campaign,
        distinct: [asc: c.id],
        join: t in assoc(c, :tasks),
        join: p in assoc(c, :program),
        where:
          c.delivery_start <= ^forty_eight_hours_from_now and
            c.delivery_start >= ^now and
            p.public == true and
            is_nil(t.assigned_rider_id),
        select: c

    Repo.all(query)
    |> Repo.preload([:program, :tasks])
  end

  @doc """
  Returns campaigns whose delivery window ended within the given time range.

  The range is exclusive at the start and inclusive at the end: (from, to]

  ## Parameters
    - `from_datetime` - Start of the time window (exclusive)
    - `to_datetime` - End of the time window (inclusive)
  """
  def list_campaigns_ended_between(from_datetime, to_datetime) do
    query =
      from c in Campaign,
        where:
          c.delivery_end > ^from_datetime and
            c.delivery_end <= ^to_datetime,
        select: c

    Repo.all(query)
  end

  @doc """
  Fetches how many open vs filled tasks there are (optionally, by week)
  and groups them by campaign ID.
  Written in order to show how "full" a campaign is.
  """
  def get_total_tasks_and_open_tasks(start_time \\ nil, end_time \\ nil) do
    query =
      from t in Task,
        as: :task,
        join: c in assoc(t, :campaign),
        as: :campaign

    query =
      if start_time && end_time do
        query
        |> where(
          [campaign: c],
          c.delivery_start >= ^start_time and c.delivery_start <= ^end_time
        )
      else
        query
      end

    group_task_counts(query)
  end

  @doc """
  Like `get_total_tasks_and_open_tasks/2`, but only for the given campaigns. Campaigns
  without tasks are left out of the result.
  """
  def task_counts([]), do: %{}

  def task_counts(campaign_ids) do
    from(t in Task, as: :task, join: c in assoc(t, :campaign), as: :campaign)
    |> where([campaign: c], c.id in ^campaign_ids)
    |> group_task_counts()
  end

  defp group_task_counts(query) do
    query =
      from [task: t, campaign: c] in query,
        group_by: c.id,
        select: %{
          campaign_id: c.id,
          total_tasks: count(t.id),
          filled_tasks:
            sum(fragment("CASE WHEN ? IS NULL THEN 0 ELSE 1 END", t.assigned_rider_id)),
          rider_ids: fragment("array_agg(?)", t.assigned_rider_id)
        }

    Repo.all(query)
    |> Enum.into(
      %{},
      fn x ->
        {x.campaign_id,
         %{
           rider_ids_counts: Enum.frequencies(x.rider_ids),
           total_tasks: x.total_tasks,
           filled_tasks: x.filled_tasks
         }}
      end
    )
  end

  alias BikeBrigade.Delivery.CampaignRider

  def get_campaign_rider_by_id(campaign_id, rider_id) do
    CampaignRider |> Repo.get_by(campaign_id: campaign_id, rider_id: rider_id)
  end

  def get_campaign_rider!(token) do
    query =
      from cr in CampaignRider,
        join: c in assoc(cr, :campaign),
        join: r in assoc(cr, :rider),
        left_join: t in assoc(c, :tasks),
        on: t.assigned_rider_id == r.id,
        # TODO make this join dor distance some kind of function
        left_join: pl in assoc(t, :pickup_location),
        left_join: dl in assoc(t, :dropoff_location),
        order_by: st_distance(pl.coords, dl.coords),
        where: cr.token == ^token,
        preload: [
          campaign: [:program, :location],
          rider: {r, [:location, assigned_tasks: {t, [:dropoff_location, task_items: :item]}]}
        ]

    Repo.one!(query)
  end

  def create_campaign_rider(attrs \\ %{}) do
    %CampaignRider{}
    |> CampaignRider.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:rider_capacity, :notes, :pickup_window, :enter_building]},
      conflict_target: [:rider_id, :campaign_id],
      returning: true
    )
    |> broadcast(:campaign_rider_created)
  end

  def update_campaign_rider(%CampaignRider{} = rider, attrs) do
    rider
    |> CampaignRider.changeset(attrs)
    |> Repo.update()
    |> broadcast(:campaign_rider_updated)
  end

  def delete_campaign_rider(%CampaignRider{} = campaign_rider) do
    Repo.delete(campaign_rider)
    |> broadcast(:campaign_rider_deleted)
  end

  def create_task_for_campaign(campaign, attrs \\ %{}, opts \\ []) do
    # TODO handle conflicts for multiple task items here
    # TODO this looks a lot like Task.changeset_for_campaign()
    %Task{
      pickup_location: campaign.location,
      campaign_id: campaign.id
    }
    |> Task.changeset(attrs, opts)
    |> Repo.insert()
    |> broadcast(:task_created)
  end

  @doc """
  Creates a campaign.
  """
  def create_campaign(attrs \\ %{}) do
    %Campaign{}
    |> Campaign.changeset(attrs)
    |> Repo.insert()
  end

  def new_campaign(attrs \\ %{}) do
    today = LocalizedDateTime.today()
    start_time = ~T[17:00:00]
    end_time = ~T[19:30:00]

    delivery_start = LocalizedDateTime.new!(today, start_time)
    delivery_end = LocalizedDateTime.new!(today, end_time)

    %Campaign{
      delivery_start: delivery_start,
      delivery_end: delivery_end
    }
    |> Campaign.changeset(attrs)
    |> Ecto.Changeset.apply_changes()
  end

  def get_campaign(id, opts \\ []) do
    preload = Keyword.get(opts, :preload, [:location, :program])

    Repo.get(Campaign, id)
    |> Repo.preload(preload)
  end

  def get_campaign!(id, opts \\ []) do
    preload = Keyword.get(opts, :preload, [:location, :program])

    Repo.get!(Campaign, id)
    |> Repo.preload(preload)
  end

  @doc """
  Returns a tuple of `{riders, tasks}` for a `campaign`. Riders are pre-loaded with their assigned tasks,
  and tasks are pre-loaded with the assigned rider, and task_items/items.
  """
  def campaign_riders_and_tasks(%Campaign{} = campaign) do
    campaign =
      campaign
      |> Repo.preload(:location)

    all_tasks =
      from(t in Task,
        as: :task,
        where: t.campaign_id == ^campaign.id,
        select: t
      )
      |> task_load_location()
      |> order_by(:id)
      |> Repo.all()
      |> Repo.preload([:pickup_location, dropoff_location: [:neighborhood], task_items: [:item]])

    # Backup-only riders stay out of the regular rider roster. Riders who are both
    # backups and assigned deliveries stay in it so their task assignments resolve
    # in the in-memory preload below.
    assigned_rider_ids =
      all_tasks
      |> Enum.map(& &1.assigned_rider_id)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    all_riders =
      Repo.all(
        from cr in CampaignRider,
          join: r in assoc(cr, :rider),
          left_join: l in assoc(r, :location),
          where:
            cr.campaign_id == ^campaign.id and
              (cr.backup_rider == false or r.id in ^assigned_rider_ids),
          order_by: r.name,
          select: r,
          select_merge: %{
            distance: st_distance(l.coords, ^campaign.location.coords),
            task_notes: cr.notes,
            task_capacity: cr.rider_capacity,
            task_enter_building: cr.enter_building,
            pickup_window: cr.pickup_window,
            delivery_url_token: cr.token
          }
      )
      |> Repo.preload([:location, :total_stats])

    # Does a nested preload to get tasks' assigned riders without doing an extra db query
    tasks = Repo.preload(all_tasks, assigned_rider: fn _ -> all_riders end)

    riders = Repo.preload(all_riders, assigned_tasks: fn _ -> all_tasks end)

    {riders, tasks}
  end

  @doc """
  The ids, out of `campaign_ids`, of campaigns the rider has signed up for as a backup rider.
  """
  def backup_campaign_ids(nil, _campaign_ids), do: MapSet.new()
  def backup_campaign_ids(_rider_id, []), do: MapSet.new()

  def backup_campaign_ids(rider_id, campaign_ids) do
    from(cr in CampaignRider,
      where: cr.rider_id == ^rider_id and cr.backup_rider and cr.campaign_id in ^campaign_ids,
      select: cr.campaign_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  def get_backup_riders(%Campaign{} = campaign) do
    assigned_tasks =
      Repo.all(
        from t in Task,
          where: t.campaign_id == ^campaign.id and not is_nil(t.assigned_rider_id),
          order_by: t.id
      )

    backup_riders =
      Repo.all(
        from cr in CampaignRider,
          join: r in assoc(cr, :rider),
          where: cr.campaign_id == ^campaign.id and cr.backup_rider == true,
          order_by: r.name,
          select: r,
          select_merge: %{
            task_notes: cr.notes,
            task_capacity: cr.rider_capacity,
            task_enter_building: cr.enter_building,
            pickup_window: cr.pickup_window,
            delivery_url_token: cr.token
          }
      )
      |> Repo.preload([:total_stats, assigned_tasks: fn _ -> assigned_tasks end])

    backup_riders
  end

  def create_backup_campaign_rider(attrs \\ %{}) do
    attrs = Map.put(attrs, "backup_rider", true)

    %CampaignRider{}
    |> CampaignRider.changeset(attrs)
    |> Repo.insert(
      on_conflict:
        {:replace, [:rider_capacity, :notes, :pickup_window, :enter_building, :backup_rider]},
      conflict_target: [:rider_id, :campaign_id]
    )
    |> broadcast(:campaign_rider_created)
  end

  def remove_backup_rider_from_campaign(%Campaign{} = campaign, rider_id) do
    Repo.transaction(fn ->
      lock_campaign!(campaign.id)

      case Repo.get_by(CampaignRider,
             campaign_id: campaign.id,
             rider_id: rider_id,
             backup_rider: true
           ) do
        nil ->
          Repo.rollback(:not_found)

        campaign_rider ->
          result =
            if rider_assigned_to_campaign?(campaign, rider_id) do
              update_campaign_rider(campaign_rider, %{backup_rider: false})
            else
              Repo.delete(campaign_rider)
              |> broadcast(:campaign_rider_deleted)
            end

          case result do
            {:ok, campaign_rider} -> campaign_rider
            {:error, reason} -> Repo.rollback(reason)
          end
      end
    end)
  end

  defp lock_campaign!(campaign_id) do
    from(c in Campaign, where: c.id == ^campaign_id, select: c.id, lock: "FOR UPDATE")
    |> Repo.one!()

    :ok
  end

  # TODO RENAME TO TODAYS TASKS

  def latest_campaign_tasks(rider) do
    # This is hacky, better to refigure out how we present this
    today = LocalizedDateTime.today()
    end_of_today = LocalizedDateTime.new!(today, ~T[23:59:59])
    start_of_yesterday = Date.add(today, -1) |> LocalizedDateTime.new!(~T[00:00:00])

    query =
      from c in Campaign,
        join: t in assoc(c, :tasks),
        join: cr in CampaignRider,
        on: cr.rider_id == ^rider.id and cr.campaign_id == c.id,
        where: c.delivery_start <= ^end_of_today and c.delivery_start >= ^start_of_yesterday,
        where: t.assigned_rider_id == ^rider.id,
        select: c,
        select_merge: %{delivery_url_token: cr.token, rider_pickup_window: cr.pickup_window},
        order_by: [desc: c.delivery_start, asc: t.id],
        preload: [tasks: t]

    Repo.all(query)
    |> Repo.preload([:program, tasks: [:dropoff_location, task_items: :item]])
  end

  @doc """
  Assigned and completed task counts for each rider in a campaign, as
  `%{rider_id => {total, completed}}`.
  """
  def delivery_progress_by_rider(campaign_id) do
    query =
      from t in Task,
        where: t.campaign_id == ^campaign_id and not is_nil(t.assigned_rider_id),
        group_by: t.assigned_rider_id,
        select:
          {t.assigned_rider_id,
           {count(t.id), filter(count(t.id), t.delivery_status == :completed)}}

    Repo.all(query)
    |> Map.new()
  end

  def campaigns_per_rider(rider) do
    query = from c in CampaignRider, where: c.rider_id == ^rider.id, select: count(c.id)
    Repo.one(query)
  end

  def hacky_assign(%Campaign{} = campaign, user_id) do
    Repo.transaction(fn ->
      lock_campaign!(campaign.id)
      do_hacky_assign(campaign, user_id)
    end)
  end

  defp do_hacky_assign(campaign, user_id) do
    riders_query =
      from r in Rider,
        join: cr in CampaignRider,
        on: cr.rider_id == r.id and cr.campaign_id == ^campaign.id,
        join: l in assoc(r, :location),
        order_by: [
          desc: cr.rider_capacity,
          asc: r.max_distance - st_distance(l.coords, ^campaign.location.coords)
        ],
        left_join: t in Task,
        on: t.assigned_rider_id == r.id and t.campaign_id == ^campaign.id,
        where: cr.backup_rider == false,
        preload: [:location, assigned_tasks: {t, :task_items}],
        select: {r, cr.rider_capacity}

    riders = Repo.all(riders_query)

    require Logger

    for {rider, rider_capacity} <- riders do
      if task_count(rider.assigned_tasks) < rider_capacity do
        tasks =
          if rider_capacity > 1 do
            Repo.all(
              from t in Task,
                where: t.campaign_id == ^campaign.id and is_nil(t.assigned_rider_id),
                join: pl in assoc(t, :pickup_location),
                join: dl in assoc(t, :dropoff_location),
                preload: [task_items: :item],
                order_by: st_distance(pl.coords, dl.coords)
            )
          else
            Repo.all(
              from t in Task,
                where: t.campaign_id == ^campaign.id and is_nil(t.assigned_rider_id),
                join: dl in assoc(t, :dropoff_location),
                preload: [task_items: :item],
                order_by: st_distance(dl.coords, ^rider.location.coords)
            )
          end
          |> Repo.preload([:assigned_rider])

        {to_assign, _tasks} = Enum.split(tasks, rider_capacity)

        Logger.info("Assigning #{Enum.count(to_assign)} items to #{rider.name}")

        for task <- to_assign do
          do_assign_task(task, rider.id, user_id)
        end
      end
    end
  end

  def change_campaign(campaign, attrs \\ %{}) do
    Campaign.changeset(campaign, attrs)
  end

  def update_campaign(campaign, attrs, opts \\ []) do
    campaign
    |> Campaign.changeset(attrs, opts)
    |> Repo.update()
    |> broadcast(:campaign_updated)
  end

  def delete_campaign(%Campaign{} = campaign) do
    Repo.delete(campaign)
  end

  @campaign_message_directives ~w(rider_name program_name pickup_address delivery_date pickup_window delivery_details_url task_details task_count directions)
  def campaign_message_directives do
    @campaign_message_directives
  end

  def send_campaign_messages(%Campaign{} = campaign) do
    campaign = Repo.preload(campaign, [:location, :instructions_template, :program])
    {riders, _} = campaign_riders_and_tasks(campaign)

    # campaign_riders_and_tasks/1 excludes backup-only riders while retaining
    # backup riders who have specific deliveries. Regular riders copied or added
    # without a delivery should not receive campaign itinerary messages either.
    riders = Enum.filter(riders, &Enum.any?(&1.assigned_tasks))

    msgs =
      for rider <- riders, rider != nil do
        {:ok, msg} = send_campaign_message(%Campaign{} = campaign, rider)

        msg
      end

    {:ok, msgs}
  end

  def send_campaign_message(%Campaign{} = campaign, rider) do
    body =
      render_campaign_message_for_rider(
        campaign,
        campaign.instructions_template.body,
        rider
      )

    {:ok, msg} = Messaging.send_message_in_chunks(campaign, body, rider)

    if rider.text_based_itinerary do
      send_text_based_itinerary(rider, campaign)
    end

    {:ok, msg}
  end

  defp send_text_based_itinerary(rider, campaign) do
    template = """
    1. Pickup
    • {{{task_count}}}
    • {{{pickup_address}}}
    • {{{pickup_window}}}

    2. Drop-off
    {{{task_details}}}

    {{{directions}}}
    """

    body =
      render_campaign_message_for_rider(
        campaign,
        template,
        rider
      )

    Messaging.send_message_in_chunks(campaign, body, rider)
  end

  def render_campaign_message_for_rider(campaign, nil, rider),
    do: render_campaign_message_for_rider(campaign, "", rider)

  def render_campaign_message_for_rider(%Campaign{} = campaign, message, %Rider{} = rider)
      when is_binary(message) do
    tasks =
      rider.assigned_tasks
      |> Enum.sort_by(& &1.delivery_distance)

    # TODO: referncing CampaignHelpers here is bad!
    # need to move this into Task or Delivery
    pickup_window = BikeBrigadeWeb.CampaignHelpers.pickup_window(campaign, rider)

    locations = [campaign.location | Enum.map(tasks, & &1.dropoff_location)]

    task_details =
      for task <- tasks do
        "Name: #{task.dropoff_name}\nPhone: #{task.dropoff_phone}\nType: #{BikeBrigadeWeb.CampaignHelpers.request_type(task)}\nAddress: #{task.dropoff_location}\nNotes: #{task.delivery_instructions}"
      end
      |> Enum.join("\n\n")

    directions = BikeBrigade.GoogleMaps.directions_url(rider.location, locations)
    delivery_details_url = url(~p"/app/delivery/#{rider.delivery_url_token}")

    campaign_date = LocalizedDateTime.to_date(campaign.delivery_start)

    formatted_date =
      "#{Calendar.strftime(campaign_date, "%a %b")} #{Inflex.ordinalize(campaign_date.day)}"

    assigns = %{
      rider_name: first_name(rider),
      program_name: campaign.program.name,
      pickup_address: campaign.location,
      task_details: task_details,
      directions: directions,
      task_count: humanized_task_count(tasks),
      pickup_window: pickup_window,
      delivery_details_url: delivery_details_url,
      delivery_date: formatted_date
    }

    Mustache.render(message, assigns)
  end

  def campaign_rider_token(%Campaign{} = campaign, %Rider{} = rider) do
    # TODO
    # this is very inefficient to look up each time, which we could cache these
    query =
      from cr in CampaignRider,
        where: cr.rider_id == ^rider.id and cr.campaign_id == ^campaign.id

    case Repo.one(query) do
      %CampaignRider{token: nil} = cr ->
        cr =
          cr
          |> CampaignRider.gen_token_changeset()
          |> Repo.update!()

        cr.token

      %CampaignRider{token: token} ->
        token

      _ ->
        nil
    end
  end

  @doc """
  Atomically unassigns a rider's campaign tasks and removes regular membership.
  Backup membership is preserved.
  """
  def remove_rider_from_campaign(%Campaign{} = campaign, rider_id, user_id) do
    Repo.transaction(fn ->
      lock_campaign!(campaign.id)

      tasks =
        from(t in Task,
          where: t.campaign_id == ^campaign.id and t.assigned_rider_id == ^rider_id,
          lock: "FOR UPDATE"
        )
        |> Repo.all()

      tasks = Enum.map(tasks, &do_unassign_task(&1, rider_id, user_id))
      delete_regular_campaign_rider(campaign.id, rider_id)
      tasks
    end)
  end

  defp delete_regular_campaign_rider(campaign_id, rider_id) do
    case Repo.get_by(CampaignRider, campaign_id: campaign_id, rider_id: rider_id) do
      %CampaignRider{backup_rider: false} = campaign_rider ->
        case delete_campaign_rider(campaign_rider) do
          {:ok, _campaign_rider} -> :ok
          {:error, reason} -> Repo.rollback(reason)
        end

      _ ->
        :ok
    end
  end

  defp rider_assigned_to_campaign?(%{id: campaign_id}, rider_id) do
    rider_assigned_to_campaign?(campaign_id, rider_id)
  end

  defp rider_assigned_to_campaign?(campaign_id, rider_id) do
    Repo.exists?(
      from t in Task,
        where: t.campaign_id == ^campaign_id and t.assigned_rider_id == ^rider_id
    )
  end

  defp ensure_campaign_rider!(campaign_id, rider_id) do
    unless Repo.exists?(
             from cr in CampaignRider,
               where: cr.campaign_id == ^campaign_id and cr.rider_id == ^rider_id
           ) do
      Repo.rollback(:rider_not_in_campaign)
    end
  end

  defp lock_task!(task_id) do
    from(t in Task, where: t.id == ^task_id, lock: "FOR UPDATE")
    |> Repo.one!()
  end

  alias BikeBrigade.Delivery.Program

  @doc """
  Returns the list of programs.

  ## Examples

      iex> list_programs()
      [%Program{}, ...]

  """
  def list_programs(opts \\ []) do
    preload = Keyword.get(opts, :preload, [])

    query =
      from p in Program,
        as: :program,
        order_by: [desc: p.active, asc: p.name]

    query =
      if search = opts[:search] do
        query
        |> where([program: p], ilike(p.name, ^"%#{search}%"))
      else
        query
      end

    query =
      if opts[:with_campaign_count] do
        from p in query,
          left_join: c in assoc(p, :campaigns),
          group_by: p.id,
          select_merge: %{campaign_count: count(c)}
      else
        query
      end

    Repo.all(query)
    |> Repo.preload(preload)
  end

  @doc """
  Gets a single program.

  Raises `Ecto.NoResultsError` if the Program does not exist.

  ## Examples

      iex> get_program!(123)
      %Program{}

      iex> get_program!(456)
      ** (Ecto.NoResultsError)

  """
  def get_program!(id, opts \\ []) do
    preload = Keyword.get(opts, :preload, [])

    Repo.get!(Program, id)
    |> Repo.preload(preload)
  end

  def get_program_by_name(name, opts \\ []) do
    preload = Keyword.get(opts, :preload, [])

    Program
    |> Repo.get_by(name: name)
    |> Repo.preload(preload)
  end

  @doc """
  Creates a program.

  ## Examples

      iex> create_program(%{field: value})
      {:ok, %Program{}}

      iex> create_program(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_program(attrs \\ %{}) do
    %Program{}
    |> Program.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a program.

  ## Examples

      iex> update_program(program, %{field: new_value})
      {:ok, %Program{}}

      iex> update_program(program, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_program(%Program{} = program, attrs) do
    program
    |> Program.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a program.

  ## Examples

      iex> delete_program(program)
      {:ok, %Program{}}

      iex> delete_program(program)
      {:error, %Ecto.Changeset{}}

  """
  def delete_program(%Program{} = program) do
    Repo.delete(program)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking program changes.

  ## Examples

      iex> change_program(program)
      %Ecto.Changeset{data: %Program{}}

  """
  def change_program(%Program{} = program, attrs \\ %{}) do
    Program.changeset(program, attrs)
  end

  def subscribe do
    Phoenix.PubSub.subscribe(BikeBrigade.PubSub, "delivery")
  end

  defp broadcast({:error, _reason} = error, _event), do: error

  defp broadcast({:ok, struct}, event) do
    Phoenix.PubSub.broadcast(BikeBrigade.PubSub, "delivery", {event, struct})
    {:ok, struct}
  end

  alias BikeBrigade.Delivery.Item

  @doc """
  Returns the list of items.

  ## Examples

      iex> list_items()
      [%Item{}, ...]

      iex> list_items(42)
      [%Item{program_id: 42, …}, …]

  """
  def list_items(program_id \\ nil) do
    query = from i in Item, order_by: i.name

    query =
      if program_id do
        query
        |> where([i], i.program_id == ^program_id)
      else
        query
      end

    Repo.all(query)
    |> Repo.preload(:program)
  end

  @doc """
  Gets a single item.

  Raises `Ecto.NoResultsError` if the Item does not exist.

  ## Examples

      iex> get_item!(123)
      %Item{}

      iex> get_item!(456)
      ** (Ecto.NoResultsError)

  """
  def get_item!(id), do: Repo.get!(Item, id)

  @doc """
  Creates a item.

  ## Examples

      iex> create_item(%{field: value})
      {:ok, %Item{}}

      iex> create_item(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_item(attrs \\ %{}) do
    %Item{}
    |> Item.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a item.

  ## Examples

      iex> update_item(item, %{field: new_value})
      {:ok, %Item{}}

      iex> update_item(item, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_item(%Item{} = item, attrs) do
    item
    |> Item.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a item.

  ## Examples

      iex> delete_item(item)
      {:ok, %Item{}}

      iex> delete_item(item)
      {:error, %Ecto.Changeset{}}

  """
  def delete_item(%Item{} = item) do
    Repo.delete(item)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking item changes.

  ## Examples

      iex> change_item(item)
      %Ecto.Changeset{data: %Item{}}

  """
  def change_item(%Item{} = item, attrs \\ %{}) do
    Item.changeset(item, attrs)
  end

  alias BikeBrigade.Delivery.Opportunity

  @doc """
  Returns the list of opportunities.

  ## Examples

      iex> list_opportunities()
      [%Opportunity{}, ...]

  """
  def list_opportunities(opts \\ []) do
    query =
      from o in Opportunity,
        as: :opportunity,
        left_join: p in assoc(o, :program),
        as: :program,
        on: o.program_id == p.id,
        where: ^opportunities_filter(opts)

    query =
      case {Keyword.get(opts, :sort_order, :asc), Keyword.get(opts, :sort_field, :delivery_start)} do
        {order, :program_name} ->
          query
          |> order_by([{^order, as(:program).name}, asc: as(:opportunity).delivery_start])

        {order, :program_lead} ->
          query
          |> join(:left, [o, p], l in assoc(p, :lead), as: :lead)
          |> order_by([{^order, as(:lead).name}, asc: as(:opportunity).delivery_start])

        {order, field} when order in [:asc, :desc] and is_atom(field) ->
          query
          |> order_by([{^order, ^field}])
      end

    preload = Keyword.get(opts, :preload, [])

    Repo.all(query)
    |> Repo.preload(preload)
  end

  defp opportunities_filter(opts) do
    filter = true

    filter =
      case Keyword.fetch(opts, :published) do
        {:ok, true} -> dynamic([o], ^filter and o.published == true)
        _ -> filter
      end

    filter =
      case Keyword.fetch(opts, :start_date) do
        {:ok, date} ->
          date_time = LocalizedDateTime.new!(date, ~T[00:00:00])
          dynamic([o], ^filter and o.delivery_start >= ^date_time)

        _ ->
          filter
      end

    filter =
      case Keyword.fetch(opts, :end_date) do
        {:ok, date} ->
          date_time = LocalizedDateTime.new!(date, ~T[23:59:59])
          dynamic([o], ^filter and o.delivery_start <= ^date_time)

        _ ->
          filter
      end

    filter
  end

  def get_opportunity(id, opts \\ []) do
    preload = Keyword.get(opts, :preload, [:location, :program])

    Repo.get!(Opportunity, id)
    |> Repo.preload(preload)
  end

  def create_opportunity(attrs \\ %{}) do
    %Opportunity{}
    |> Opportunity.changeset(attrs)
    |> Repo.insert()
    |> broadcast(:opportunity_created)
  end

  def update_opportunity(%Opportunity{} = opportunity, attrs \\ %{}) do
    opportunity
    |> Opportunity.changeset(attrs)
    |> Repo.update()
    |> broadcast(:opportunity_updated)
  end

  def create_or_update_opportunity(%Opportunity{} = opportunity, attrs \\ %{}) do
    if opportunity.id do
      update_opportunity(opportunity, attrs)
    else
      create_opportunity(attrs)
    end
  end

  def delete_opportunity(%Opportunity{} = opportunity) do
    Repo.delete(opportunity)
    |> broadcast(:opportunity_deleted)
  end

  def change_opportunity(%Opportunity{} = opportunity, attrs \\ %{}) do
    Opportunity.changeset(opportunity, attrs)
  end

  alias BikeBrigade.Delivery.DeliveryNote

  @doc """
  Returns the list of delivery notes.

  ## Examples

      iex> list_delivery_notes()
      [%DeliveryNote{}, ...]

  """
  def list_delivery_notes(opts \\ []) do
    preload = Keyword.get(opts, :preload, [:rider, :resolved_by, task: [campaign: :program]])

    from(dn in DeliveryNote,
      order_by: [desc: dn.inserted_at]
    )
    |> Repo.all()
    |> Repo.preload(preload)
  end

  @doc """
  Creates a delivery note.

  ## Examples

      iex> create_delivery_note(%{note: "value", rider_id: 1, task_id: 1})
      {:ok, %DeliveryNote{}}

      iex> create_delivery_note(%{note: ""})
      {:error, %Ecto.Changeset{}}

  """
  def create_delivery_note(attrs \\ %{}) do
    %DeliveryNote{}
    |> DeliveryNote.changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, delivery_note} = result ->
        # Preload associations for broadcasting
        delivery_note =
          Repo.preload(delivery_note, [:rider, :resolved_by, task: [campaign: :program]])

        broadcast({:ok, delivery_note}, :delivery_note_created)

        Elixir.Task.start(fn ->
          Slack.DeliveryNotes.notify_note_created!(delivery_note)
        end)

        result

      error ->
        error
    end
  end

  @doc """
  Gets a single delivery note.

  Raises `Ecto.NoResultsError` if the DeliveryNote does not exist.
  """
  def get_delivery_note!(id, opts \\ []) do
    preload = Keyword.get(opts, :preload, [:rider, :task, :resolved_by])

    Repo.get!(DeliveryNote, id)
    |> Repo.preload(preload)
  end

  @doc """
  Marks a delivery note as resolved.

  ## Examples

      iex> resolve_delivery_note(delivery_note, user_id)
      {:ok, %DeliveryNote{}}

  """
  def resolve_delivery_note(%DeliveryNote{} = delivery_note, user_id) do
    delivery_note
    |> DeliveryNote.resolve_changeset(user_id)
    |> Repo.update()
    |> case do
      {:ok, updated_note} ->
        updated_note =
          Repo.preload(updated_note, [:rider, :resolved_by, task: [campaign: :program]],
            force: true
          )

        broadcast({:ok, updated_note}, :delivery_note_updated)

        Elixir.Task.start(fn ->
          Slack.DeliveryNotes.notify_note_resolved!(updated_note, updated_note.resolved_by)
        end)

        {:ok, updated_note}

      error ->
        error
    end
  end

  @doc """
  Marks a delivery note as unresolved.

  ## Examples

      iex> unresolve_delivery_note(delivery_note)
      {:ok, %DeliveryNote{}}

  """
  def unresolve_delivery_note(%DeliveryNote{} = delivery_note) do
    delivery_note
    |> DeliveryNote.unresolve_changeset()
    |> Repo.update()
    |> case do
      {:ok, updated_note} ->
        updated_note =
          Repo.preload(updated_note, [:rider, :resolved_by, task: [campaign: :program]],
            force: true
          )

        broadcast({:ok, updated_note}, :delivery_note_updated)
        {:ok, updated_note}

      error ->
        error
    end
  end
end
