# AGENTS.md

This file provides guidance to coding agents working in this repository.

## Development Environment & Setup

This is an Elixir/Phoenix application using [devenv](https://devenv.sh) (on Nix) for development environment management, including Postgres. The setup requires:

1. **Prerequisites**: Nix, devenv, and direnv
2. **Initial setup**: Review `.envrc` and authorize it with `direnv allow .`, then run `direnv exec . devenv up -d` and `direnv exec . mix bb.init`
3. **Daily development**: Ensure postgres is running with `direnv exec . devenv up -d` (`devenv down` stops it)

### Running Commands with direnv

The repository's `.envrc` contains `use devenv`, which loads the environment defined in `devenv.nix`. Run build, test, dependency, and runtime commands through `direnv exec .` from the repository root. This explicitly loads the project's toolchain and environment without relying on the environment inherited by the Codex daemon or on interactive shell hooks.

- Prefix the commands listed below with `direnv exec .`, for example `direnv exec . scripts/test`, `direnv exec . scripts/format`, or `direnv exec . mix compile`.
- To run a command in a subdirectory, activate the environment before changing directories: `direnv exec . sh -c 'cd assets && yarn install'`.
- Use the tool versions and environment variables provided by devenv. Plain file inspection and Git commands do not need the wrapper.
- If environment activation fails, diagnose the failure before continuing. Do not silently fall back to globally installed tools or change `devenv.nix` merely to match the host environment.

## Common Commands

### Development
- **Start server**: `scripts/server` (starts Phoenix server with IEx console)
- **Run all tests**: `scripts/test`
- **Run specific test**: `scripts/test path/to/test.exs:LINENUMBER`
- **Format code**: `scripts/format`
- **Update dependencies**: `mix setup`

### Mix Aliases
- **Initialize project**: `mix bb.init` (copies env, installs deps, runs setup)
- **Setup dependencies**: `mix setup` (gets deps, migrates DB, installs npm packages)
- **Database operations**: `mix ecto.setup`, `mix ecto.reset`
- **Deploy assets**: `mix assets.deploy`

### Testing
All tests require the test database to be set up. The `scripts/test` command handles database creation and migration automatically.

## Architecture Overview

### Core Domain Structure
The application follows Phoenix context patterns with these main domains:

- **BikeBrigade.Delivery**: Core delivery operations (campaigns, tasks, opportunities, programs)
- **BikeBrigade.Riders**: Rider management, tags, and statistics
- **BikeBrigade.Messaging**: SMS, Slack integration, message templates, and banners
- **BikeBrigade.Locations**: Geographic data, neighborhoods, and location management
- **BikeBrigade.Accounts**: User authentication and management

### Key Components

**External Integrations**:
- Google APIs (Drive, Sheets, Storage, Maps)
- Twilio for SMS
- Slack API
- Mailchimp integration

**Real-time Features**:
- Phoenix LiveView for interactive UI
- Phoenix PubSub for real-time updates
- Presence tracking for user status

**Data Layer**:
- PostgreSQL with PostGIS for geographic data
- Ecto for database operations
- Custom views for statistics and reporting

### Frontend Architecture
- **Phoenix LiveView**: Primary UI framework for real-time interactions
- **TailwindCSS**: Styling framework
- **Alpine.js**: JavaScript interactivity (v3)
- **LeafletJS**: Map functionality
- **Chart.js**: Data visualization

### File Organization
- `lib/bike_brigade/`: Core business logic contexts
- `lib/bike_brigade_web/`: Web interface (controllers, live views, components)
- `priv/repo/migrations/`: Database migrations
- `priv/repo/sql/`: Database views and functions
- `assets/`: Frontend assets (JS, CSS)
- `scripts/`: Development utility scripts

### Testing Strategy
- Context tests in `test/bike_brigade/`
- LiveView tests in `test/bike_brigade_web/live/`
- Controller tests in `test/bike_brigade_web/controllers/`
- Fixtures and support modules in `test/support/`

## Development Notes

### Code Style
- **ALWAYS run `scripts/format` before committing changes or presenting final code**

### UI Conventions
The UI is moving from hand-written Tailwind (a Tailwind UI port) to [daisyUI](https://daisyui.com) components on top of Tailwind v4. Progress is tracked in `docs/daisyui-migration.md`. For any new or touched UI code:

- **Use core components first** (`lib/bike_brigade_web/core_components.ex`): `<.button>`, `<.input>`, `<.table>`, `<.modal>`, `<.slideover>`, `<.header>`, etc. See them all at `/dev/components` in dev.
- **Then daisyUI component classes** (`btn`, `badge`, `card`, `alert`, `menu`, `stat`, ...) rather than rebuilding them from utilities.
- **Only use theme colors**: `primary`, `secondary`, `accent`, `neutral`, `base-100/200/300`, `base-content`, `info`, `success`, `warning`, `error` (with opacity modifiers like `text-base-content/60` for muted text). Never hard-code palette colors like `text-gray-500` or `bg-indigo-600`; `scripts/lint_ui` lists them.
- **Lay out rows with `flex` + `gap`**, not `space-x-*`, especially when items wrap, change direction at a breakpoint (`space-y-1 md:space-x-2`), or carry their own margins. `space-y-*` is fine for a simple vertical stack of blocks.
- Themes live in `assets/css/app.css` (`bikebrigade`, plus `bikebrigade-dark` which isn't exposed to users yet). Change colors, radii and sizes there, not in templates.
- Check UI changes in the browser at desktop and phone widths.

### Database
The application uses PostgreSQL with several extensions including PostGIS for geographic data, fuzzystrmatch for fuzzy matching, and unaccent for text processing.

### Deployment
- **Staging**: Force push to staging branch using `scripts/deploy_staging`
- **Production**: Automatic deployment on pushes to main branch

### Distributed Architecture
Uses Horde and libcluster for distributed Elixir deployments with automatic node discovery and process distribution.
