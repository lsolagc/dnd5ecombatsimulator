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

# The browser sees the compiled CSS, not the .scss. `bin/rails test <path>` skips test:prepare (which builds it)
# and the dev watcher can miss a change (a git stash, a checkout): stop before a missing style fails a test as
# an invisible element.
built_css = Rails.root.join("app/assets/builds/application.css")
if !built_css.exist? || Rails.root.glob("app/assets/stylesheets/**/*.scss").any? { it.mtime > built_css.mtime }
  abort "CSS desatualizado: app/assets/builds/application.css é mais antigo que app/assets/stylesheets. " \
        "Rode bin/rails dartsass:build e rode os testes de novo."
end

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # The dev image's Chromium (Debian trixie) has no usable sandbox in the container and exits on start.
  driven_by(:selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]) { it.add_argument("--no-sandbox") }
end
