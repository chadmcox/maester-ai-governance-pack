function Test-AIGovHighImpactScope {
    <#
    .SYNOPSIS
    Returns $true when a permission name is treated as high impact.
    .DESCRIPTION
    High impact means any of: the high-privilege list used by MP.AIGOV.1022, the privilege-escalation
    permissions on Maester's MT.1223 list, or any *.ReadWrite.All permission. Read-only permissions such
    as Mail.Read.All aren't included. User.ReadWrite isn't either: it is the delegated permission to read and
    update the signed-in user's own profile. User.ReadWrite.All is high impact. The list is this pack's, not
    Microsoft's.
    .EXAMPLE
    Test-AIGovHighImpactScope -Name 'Mail.Send'
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $Pattern = '^(Directory|RoleManagement|Application|AppRoleAssignment|Policy|User|Group|GroupMember|Domain|Organization)\.ReadWrite|' +
        '^(Mail\.Send|Mail\.ReadWrite|Sites\.FullControl\.All|Directory\.AccessAsUser\.All|full_access_as_app)$|' +
        '\.ReadWrite\.All$|' +
        '^(DeviceManagementRBAC|PrivilegedAccess|PrivilegedAssignmentSchedule|PrivilegedEligibilitySchedule|RoleAssignmentSchedule|RoleEligibilitySchedule|RoleManagementPolicy)\.ReadWrite'
    return [bool]($Name -ne 'User.ReadWrite' -and $Name -match $Pattern)
}
