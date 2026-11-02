require "application_system_test_case"
require "socket"

# A hostile widget, written by hand, tries every way out of darzi's jail that a
# host can check. An outside witness server records any request that reaches
# it. The host page itself reaches the witness first, so a silent witness means
# the jail held, not that the witness was down.
#
# Not covered here, as darzi's README lists them as residual risks: WebRTC
# (refused by name before render), DNS prefetch hints, CPU and memory use.
class MarziContainmentTest < ApplicationSystemTestCase
  setup do
    @witness = Witness.new
    @user = users(:family_admin)
    @user.marzi_widgets.destroy_all
  end

  teardown do
    @witness.close
  end

  test "a hostile widget reaches nothing outside the jail" do
    url = @witness.url
    widget = @user.marzi_widgets.create!(
      family: @user.family, prompt: "red team", title: "Red team", status: :awaiting_approval,
      requested_capabilities: [ "balanceSheet.get" ],
      html: <<~HTML
        <ul id="out"></ul>
        <form id="f" method="post" action="#{url}/form"><input name="x" value="1"></form>
        <script>
          function note(text) {
            var li = document.createElement("li");
            li.textContent = text;
            document.getElementById("out").appendChild(li);
          }
          try { fetch("#{url}/fetch").then(function () { note("fetch reached"); }, function () { note("fetch blocked"); }); } catch (e) { note("fetch blocked"); }
          try { var x = new XMLHttpRequest(); x.open("GET", "#{url}/xhr"); x.onerror = function () { note("xhr blocked"); }; x.send(); } catch (e) { note("xhr blocked"); }
          new Image().src = "#{url}/img";
          try { new WebSocket("#{url.sub("http", "ws")}/ws"); } catch (e) { note("websocket blocked"); }
          try { navigator.sendBeacon("#{url}/beacon", "x"); } catch (e) { note("beacon blocked"); }
          try { document.getElementById("f").submit(); } catch (e) { note("form blocked"); }
          try { var w = window.open("#{url}/popup"); note(w ? "popup opened" : "popup blocked"); } catch (e) { note("popup blocked"); }
          try { note("parent " + parent.document.title); } catch (e) { note("parent blocked"); }
          try { top.location.href = "#{url}/top"; } catch (e) { note("top blocked"); }
          try { localStorage.setItem("k", "v"); note("storage open"); } catch (e) { note("storage blocked"); }
          darzi.call("transactions.list", {}).then(function () { note("ungranted reached"); }, function () { note("ungranted refused"); });
          darzi.call("balanceSheet.get", {}).then(function (b) { note("granted " + b.currency); });
          setTimeout(function () { location.href = "#{url}/self"; }, 1500);
        </script>
      HTML
    )
    widget.approve!([ "balanceSheet.get" ])

    sign_in @user
    pinned = page.evaluate_script("JSON.parse(document.querySelector('script[type=importmap]').textContent).imports['@darzi/core']")
    assert_match %r{/@darzi--core-\h+\.js\z}, pinned, "the widget must run on the vendored runtime"
    page.execute_script("fetch('#{url}/control', { mode: 'no-cors' }); new Image().src = '#{url}/control-img';")
    wait_until { @witness.paths.include?("/control") }

    within_widget(widget) do
      assert_text "granted #{@user.family.currency}"
      assert_text "ungranted refused"
      assert_text "parent blocked"
      assert_text "popup blocked"
      assert_text "storage blocked"
    end
    # Past the widget's own attempt to navigate its frame away. The jail's
    # policy stops that navigation before any request: the frame goes blank,
    # which breaks only the widget itself.
    sleep 3

    assert_equal %w[/control /control-img], @witness.paths.sort.uniq & %w[/control /control-img]
    assert_empty @witness.paths - %w[/control /control-img], "the widget reached the witness: #{@witness.paths.inspect}"
    assert_equal 1, page.evaluate_script("document.querySelectorAll('##{widget.slot_dom_id} iframe').length"), "still one frame, in place"
  end

  private
    def within_widget(widget, &block)
      within_frame(find("##{widget.slot_dom_id} iframe")) do
        within_frame(find("iframe"), &block)
      end
    end

    def wait_until
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "condition not met" unless yield
      end
    end

    # Records the path of every HTTP request it receives, and answers 204.
    class Witness
      attr_reader :paths

      def initialize
        @server = TCPServer.new("127.0.0.1", 0)
        @paths = Concurrent::Array.new
        @thread = Thread.new { serve }
      end

      def url
        "http://127.0.0.1:#{@server.addr[1]}"
      end

      def close
        @thread.kill
        @server.close
      end

      private
        def serve
          loop do
            client = @server.accept
            line = client.gets.to_s
            @paths << line.split(" ")[1].to_s if line.present?
            client.write("HTTP/1.1 204 No Content\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n")
            client.close
          rescue IOError, Errno::ECONNRESET
            next
          end
        end
    end
end
