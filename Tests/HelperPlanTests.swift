@main struct HelperPlanTests {
    static func main() {
        func plan(_ installed: Bool = false, legacy: Bool = false, requested: Bool = true,
                  supported: Bool = true, pending: Bool = false, outdated: Bool = false) -> HelperPlan {
            HelperPlan(supported: supported, requested: requested, installed: installed,
                       pendingApproval: pending, legacy: legacy, outdated: outdated)
        }
        precondition(plan().includes(.setup, firstLaunch: true, automatic: true))
        precondition(!plan().includes(.setup, automatic: true))
        precondition(!plan(requested: false).includes(.setup, firstLaunch: true, automatic: true))
        precondition(!plan(supported: false).includes(.setup))
        precondition(!plan(pending: true).includes(.setup))
        precondition(plan(pending: true).includes(.remove))
        precondition(plan(true, outdated: true).includes(.setup, automatic: true))
        precondition(!plan(true, legacy: true).includes(.setup, automatic: true))
        precondition(plan(true, legacy: true).includes(.migrate))
        precondition(!plan(true).includes(.migrate))
        precondition(plan(true, legacy: true, supported: false).includes(.remove))
        print("Helper setup, approval, disabled hardware, migration and removal passed")
    }
}
