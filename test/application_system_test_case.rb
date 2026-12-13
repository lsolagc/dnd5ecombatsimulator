require "test_helper"
require "capybara/selenium/driver"

# Capybara 3.40 resets the session with Storage.clearDataForOrigin(origin: "*"), which
# Chrome 158+ rejects ("* is not a valid URL"). Clear the app's own origin instead.
# ponytail: drop once a Capybara release stops sending "*".
module ClearStorageForAppOrigin
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super(cmd, params.merge(origin: Capybara.current_session.server.base_url))
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageForAppOrigin)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # The dev image's Chromium (Debian trixie) has no usable sandbox in the container and exits on start.
  driven_by(:selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]) { it.add_argument("--no-sandbox") }
end
