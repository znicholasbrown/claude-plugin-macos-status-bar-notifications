import Foundation

switch CommandLine.arguments.dropFirst().first {
case "emit":
    EmitCommand.run()
default:
    // GUI mode ("run" or no argument). AppMain is defined in Task 9.
    AppMain.main()
}
