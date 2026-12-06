# frozen_string_literal: true

# Lets browsers keep fingerprinted assets for a year without revalidating.
#
# ActionDispatch::Static serves public/assets with no Cache-Control, so phones
# re-download every module on each cold start. Only digested files under
# /assets get the header: their URL changes whenever their content does.
# Undigested public files (icons, offline page) keep the default behaviour.
class ImmutableAssetCache
  CACHE_CONTROL = "public, max-age=31536000, immutable"
  DIGESTED_ASSET = %r{\A/assets/.+-[0-9a-f]{8,}\.[a-z0-9]+(?:\.[a-z0-9]+)?\z}

  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)

    if (status == 200 || status == 304) && DIGESTED_ASSET.match?(env["PATH_INFO"].to_s)
      headers["cache-control"] = CACHE_CONTROL
    end

    [ status, headers, body ]
  end
end
