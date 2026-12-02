defmodule BikeBrigade.Locations do
  import Ecto.Query, warn: false

  alias BikeBrigade.Repo
  alias BikeBrigade.Locations.Location
  alias BikeBrigade.Locations.CommunityFridge

  def neighborhood(%Location{} = location) do
    if neighborhood = Repo.preload(location, :neighborhood).neighborhood do
      neighborhood.name
    else
      "Unknown"
    end
  end

  def neighborhood(nil) do
    "Unknown"
  end

  @doc """
  The neighbourhood each of `location_ids` is in, as a map of location id to
  `%{id:, name:, outline:, lat:, lng:}`. `outline` is the neighbourhood's shape as GeoJSON,
  simplified for drawing on a map, and `lat`/`lng` a point inside it to label it at.

  For showing roughly where something is without giving its address: nothing here depends
  on where in the neighbourhood the location is.
  """
  def neighborhood_areas([]), do: %{}

  def neighborhood_areas(location_ids) do
    from(ln in "locations_neighborhoods",
      join: n in "toronto_neighborhoods",
      on: n.id == ln.neighborhood_id,
      where: ln.location_id in ^location_ids,
      select: {
        ln.location_id,
        %{
          id: n.id,
          name: n.name,
          # ~30 m tolerance: plenty at the zoom the sign-up map shows a neighbourhood at
          outline:
            fragment(
              "ST_AsGeoJSON(ST_SimplifyPreserveTopology(?::geometry, 0.0003), 5)::jsonb",
              n.geog
            ),
          lat: fragment("ST_Y(ST_PointOnSurface(?::geometry))", n.geog),
          lng: fragment("ST_X(ST_PointOnSurface(?::geometry))", n.geog)
        }
      }
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  Returns the list of community_fridges.
  """
  def list_community_fridges do
    CommunityFridge
    |> from(order_by: [desc: :active, asc: :name])
    |> preload(:location)
    |> Repo.all()
  end

  @doc """
  Gets a single community_fridge.

  Raises `Ecto.NoResultsError` if the Community fridge does not exist.
  """
  def get_community_fridge!(id) do
    CommunityFridge
    |> where([cf], cf.id == ^id)
    |> preload(:location)
    |> Repo.one!()
  end

  @doc """
  Creates a community_fridge.
  """
  def create_community_fridge(attrs \\ %{}) do
    %CommunityFridge{location: nil}
    |> CommunityFridge.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Updates a community_fridge.
  """
  def update_community_fridge(%CommunityFridge{} = community_fridge, attrs) do
    community_fridge
    |> Repo.preload(:location)
    |> CommunityFridge.changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Deletes a community_fridge.
  """
  def delete_community_fridge(%CommunityFridge{} = community_fridge) do
    Repo.delete(community_fridge)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking community_fridge changes.
  """
  def change_community_fridge(%CommunityFridge{} = community_fridge, attrs \\ %{}) do
    CommunityFridge.changeset(community_fridge, attrs)
  end
end
