module ClearStorageOfTheAppOnly
  def execute_cdp(cmd, **params)
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super(cmd, **params, origin: Capybara.current_session.server.base_url)
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageOfTheAppOnly)

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :rack_test
  end

  config.before(:each, :js, type: :system) do
    driven_by :selenium, using: ENV["SHOW_BROWSER"] ? :chrome : :headless_chrome, screen_size: [ 1400, 900 ] do |options|
      options.add_argument("--incognito")
    end
  end
end
