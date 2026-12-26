using Zmora.Rdzen;

namespace Zmora;

/// Several items chosen at once, and the shelf for copies.
public sealed partial class Okno
{
    HashSet<Guid> picked = [];      // more than one item, or empty for the ordinary choice of one
    Copied? clipboard;

    /// Everything chosen now.
    HashSet<Guid> ChosenIds => picked.Count > 0 ? [.. picked] : (title ?? layer) is { } one ? [one] : chosen >= 0 && chosen < montage.Clips.Count ? [montage.Clips[chosen].Id] : [];

    /// Ctrl adds or takes away one item, Shift takes every clip up to it.
    void PickMore(Guid id, bool range)
    {
        var all = ChosenIds;
        var k = montage.Index(id);
        if (range && k >= 0 && chosen >= 0) for (var i = Math.Min(chosen, k); i <= Math.Max(chosen, k); i++) all.Add(montage.Clips[i].Id);
        else if (all.Count > 1 && all.Remove(id)) { }
        else all.Add(id);
        if (all.Contains(id)) Choose(id);
        else if (all.Count == 1) Choose(all.First());
        picked = all.Count > 1 ? all : [];
        Note(all.Count > 1 ? Tr($"Zaznaczono: {all.Count}") : "");
        DrawAxis();
        ShowInspector();
    }

    /// The one item that the panels show.
    void Choose(Guid id)
    {
        (layer, title) = (montage.LayerOf(id)?.Id, montage.Titles.Any(t => t.Id == id) || montage.Bars.Any(b => b.Id == id) ? id : null);
        if (montage.Index(id) is >= 0 and var i && i != chosen) { Go(montage.Start(i)); chosen = i; }
    }

    void PickAll()
    {
        picked = [.. montage.Clips.Select(c => c.Id), .. montage.Layers.Select(l => l.Id), .. montage.Titles.Select(t => t.Id), .. montage.Bars.Select(b => b.Id)];
        Note(Tr($"Zaznaczono: {picked.Count}"));
        DrawAxis();
        ShowInspector();
    }

    bool CopyItems()
    {
        var x = montage.Copy(ChosenIds);
        if (x.Count == 0) { Note(Tr("Zaznacz ujęcie, przebitkę albo dźwięk.")); return false; }
        clipboard = x;
        Note(Tr($"Skopiowano: {x.Count}"));
        return true;
    }
    void CutItems() { if (CopyItems()) RemoveChosen(); }
    void PasteItems() { if (clipboard is { } x) Paste(x, Position); }

    /// Right behind what is chosen.
    void Duplicate()
    {
        var ids = ChosenIds;
        var x = montage.Copy(ids);
        if (x.Count == 0) return;
        var last = montage.Clips.ToList().FindLastIndex(c => ids.Contains(c.Id));
        Paste(x, last >= 0 ? montage.Start(last + 1) : montage.Layers.Where(l => ids.Contains(l.Id)).Max(l => montage.Origin(l) + l.Clip.Length));
    }

    void Paste(Copied x, double t)
    {
        HashSet<Guid> added = [];
        Try(m =>
        {
            var next = m.Paste(x, t, out added);
            var first = next.Clips.ToList().FindIndex(c => added.Contains(c.Id));
            (layer, title) = (first < 0 ? next.Layers.First(l => added.Contains(l.Id)).Id : null, null);
            return (next, first < 0 ? Position : next.Start(first));
        });
        if (added.Count < 2 || montage.Clips.All(c => !added.Contains(c.Id)) && montage.Layers.All(l => !added.Contains(l.Id))) return;
        picked = added;
        DrawAxis();
        ShowInspector();
    }
}
