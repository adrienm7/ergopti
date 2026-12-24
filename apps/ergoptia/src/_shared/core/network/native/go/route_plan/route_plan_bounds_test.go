// apps/ergoptia/src/_shared/core/network/native/go/route_plan/route_plan_bounds_test.go
package routeplan

import (
	"strings"
	"testing"
)

// hostOf builds a DNS name of an exact length out of 50-character labels.
func hostOf(length int) string {
	name := strings.Repeat(strings.Repeat("a", 50)+".", length/51+1)[:length]
	return strings.TrimSuffix(name, ".") + strings.Repeat("b", len(name)-len(strings.TrimSuffix(name, ".")))
}

func TestRouteOriginHostBounds(t *testing.T) {
	for origin, accepted := range map[string]bool{
		"https://registry.example":   true,
		"https://registry.example.":  true,
		"https://" + hostOf(253):     true,
		"https://" + hostOf(254):     false,
		"https://under_score.test":   false,
		"https://accentu\u00e9.test": false,
		"https://two..dots":          false,
		"https://.":                  false,
	} {
		plan, reason := NewRoutePlan([]RouteEntry{{Origin: origin, Route: "direct"}})
		if (plan != nil) != accepted || accepted != (reason == "") || !accepted && reason != RoutePlanInvalid {
			t.Errorf("%s: plan=%v reason=%q, want accepted=%v", origin, plan, reason, accepted)
		}
	}
	if host, ok := routeHost("two..dots"); host != "" || ok {
		t.Errorf("a refused host is still named: %q %v", host, ok)
	}
}

func TestRouteRelayPortBounds(t *testing.T) {
	for port, accepted := range map[string]bool{
		"0": false, "1": true, "80": true, "00080": true, "65535": true,
		"000080": false, "65536": false, "99999": false, "4294967297": false,
	} {
		plan, _ := NewRoutePlan([]RouteEntry{{Origin: "https://a.example", Route: "http://relay.example:" + port}})
		if (plan != nil) != accepted {
			t.Errorf("relay port %s: accepted=%v, want %v", port, plan != nil, accepted)
		}
	}
}

func TestRoutePlanKnowsOnlyTheHostsLookedUp(t *testing.T) {
	plan, reason := NewRoutePlan([]RouteEntry{
		{Origin: "https://one.example", Route: "direct"},
		{Origin: "https://relayed.example", Route: "http://relay.example:8080"},
		{Origin: "https://two.example", Route: "direct"},
	})
	if plan == nil {
		t.Fatalf("a mixed plan was refused: %q", reason)
	}
	if len(plan.hosts) != 3 {
		t.Errorf("the plan holds %v, want the three hosts looked up", plan.hosts)
	}
	if plan.Proxy != "http://relay.example:8080" || plan.NoProxy() != "one.example,two.example" {
		t.Errorf("got %q without %q", plan.Proxy, plan.NoProxy())
	}
}

func TestRedirectRefusesCharactersAUrlMustEscape(t *testing.T) {
	plan, _ := NewRoutePlan([]RouteEntry{{Origin: "https://a.example", Route: "direct"}})
	if route, refusal := plan.Redirect("https://a.example/blob~%20!"); route != "direct" || refusal != "" {
		t.Fatalf("an escaped target was refused: %q %q", route, refusal)
	}
	for _, character := range []string{"\\", " ", "\t", "\r", "\n", "\x00", "\x01", "\x1f", "\x7f"} {
		for _, target := range []string{"https://a.example/blob" + character + "x", character + "https://a.example/"} {
			if route, refusal := plan.Redirect(target); route != "" || refusal != RoutePlanInvalid {
				t.Errorf("%q: got %q %q", target, route, refusal)
			}
		}
	}
}
