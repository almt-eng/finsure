require "test_helper"

class ImmutableAssetCacheTest < ActiveSupport::TestCase
  setup do
    @inner = ->(_env) { [ 200, { "content-type" => "text/javascript" }, [ "" ] ] }
    @middleware = ImmutableAssetCache.new(@inner)
  end

  test "marks fingerprinted assets as immutable for a year" do
    %w[
      /assets/motion-6840c28e.js
      /assets/controllers/rule/split_action_controller-19c6abd6.js
      /assets/tailwind-dc54b85c.css
      /assets/utils/sankey_labels-0a1b2c3d.mjs
    ].each do |path|
      _status, headers, _body = @middleware.call(env_for(path))

      assert_equal ImmutableAssetCache::CACHE_CONTROL, headers["cache-control"], path
    end
  end

  test "leaves undigested and non-asset paths alone" do
    %w[/assets/motion.js /android-chrome-192x192.png /offline.html /transactions /manifest].each do |path|
      _status, headers, _body = @middleware.call(env_for(path))

      assert_nil headers["cache-control"], path
    end
  end

  test "does not cache missing assets" do
    middleware = ImmutableAssetCache.new(->(_env) { [ 404, {}, [ "" ] ] })

    _status, headers, _body = middleware.call(env_for("/assets/motion-6840c28e.js"))

    assert_nil headers["cache-control"]
  end

  test "is in the middleware stack" do
    assert_includes Rails.application.middleware.map(&:klass), ImmutableAssetCache
  end

  private
    def env_for(path)
      Rack::MockRequest.env_for(path)
    end
end
