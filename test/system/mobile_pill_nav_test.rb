require "application_system_test_case"

# The phone nav stays in the page across Turbo visits, so a tapped tab turns
# into the active capsule at once and the pill never redraws from scratch.
class MobilePillNavTest < ApplicationSystemTestCase
  setup do
    sign_in users(:family_admin)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 375, height: 812, deviceScaleFactor: 1, mobile: true)
  end

  teardown do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") rescue nil
  end

  test "the pill survives a visit and marks the tapped tab" do
    visit root_path
    pill = "nav#mobile-pill-nav"
    assert_selector "#{pill} a[aria-current='page'][href='#{root_path}']"
    page.execute_script("document.getElementById('mobile-pill-nav').dataset.marker = 'kept'")

    find("#{pill} a[href='#{transactions_path}']").click

    assert_current_path transactions_path
    assert_selector "#{pill}[data-marker='kept'] a[aria-current='page'][href='#{transactions_path}']"
    assert_selector "#{pill} a[aria-current='page']", count: 1
    # Its label shows; the other tabs keep theirs for screen readers only.
    assert_selector "#{pill} a[href='#{transactions_path}'] span.truncate"
    assert_no_selector "#{pill} a[href='#{root_path}'] span.truncate"

    page.go_back
    assert_current_path root_path
    assert_selector "#{pill}[data-marker='kept'] a[aria-current='page'][href='#{root_path}']"
  end
end
