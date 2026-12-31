// windows/platform/script_native/script_assemblies/ergopti_diagnostics_uia_proxy.cs

// Compiled at build time into ergopti_diagnostics_uia_proxy.dll ({tools.build}/windows/build_windows_script_assemblies.ps1);
// ergopti_diagnostics.ps1 loads it instead of compiling C# at run time.

using System.Reflection;
using System.Runtime.CompilerServices;
using System.Windows.Automation;
public static class ErgoptiDiagnosticUiaProxy {
 [MethodImpl(MethodImplOptions.NoInlining)]
 public static void Register(AssemblyName assembly) {
  ClientSettings.RegisterClientSideProviderAssembly(assembly);
 }
}
