namespace IncentiveEngine.Web.Components;

/// <summary>
/// One entry in a <see cref="SearchableSelect{TValue}"/>.
/// <paramref name="Label"/> is what the user sees; <paramref name="Keywords"/> is extra
/// text (e.g. a code) that typing should also match even if it isn't shown in the label.
/// </summary>
public sealed record SearchableSelectOption<TValue>(TValue Value, string Label, string? Keywords = null);
