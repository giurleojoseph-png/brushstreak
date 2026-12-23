/// Starting hours, before any sleep data. They can be changed in the app.
extension SleepSchedule {
    static let standard = SleepSchedule(wakeWeekday: 7 * 60 + 30, wakeWeekend: 9 * 60, bedtime: 0)
}
