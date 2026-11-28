import { useState } from 'react';
import type { WorkTag } from '@hentai-park/domain-model';
import { canSearchTag, navigateClick, tagHref } from './app/app-context.js';
import { t } from './i18n.js';
import { TranslatedTag } from './language-tools.js';

const NAMESPACE_LABELS: Record<string, string> = {
  female: '女性标签',
  male: '男性标签',
  artist: '画师 / 作者',
  group: '社团',
  parody: '原作',
  character: '角色',
  language: '语言',
  tag: '标签',
  category: '分类',
  cosplayer: '出演',
  mixed: '混合',
  other: '其他标签',
};

export function WorkTags({ tags, maxTerms, maxLength, navigate, onMenu }: {
  tags: WorkTag[];
  maxTerms?: number;
  maxLength?: number;
  navigate: (href: string) => void;
  onMenu: (tag: WorkTag) => void;
}) {
  const [draft, setDraft] = useState<string[] | null>(() => {
    const saved: unknown = window.history.state?.selectedTagTerms;
    return Array.isArray(saved) && saved.every(term => typeof term === 'string') ? saved : null;
  });
  const clearDraft = () => {
    const { selectedTagTerms: _, ...rest } = window.history.state ?? {};
    window.history.replaceState(rest, '');
    setDraft(null);
  };
  const terms = new Set(tags.map(tag => tag.searchTerm).filter(Boolean));
  const selected = (draft ?? []).filter(term => terms.has(term));
  const selecting = draft !== null && terms.size >= 2;
  const groups = new Map<string, WorkTag[]>();
  for (const tag of tags) {
    if (selecting && !tag.searchTerm) continue;
    const ns = tag.namespace ?? '';
    const group = groups.get(ns) ?? [];
    group.push(tag);
    groups.set(ns, group);
  }
  const submit = () => {
    const first = tags.find(tag => tag.searchTerm === selected[0]);
    if (!first || selected.length < 2) return;
    window.history.replaceState({ ...window.history.state, selectedTagTerms: selected }, '');
    navigate(tagHref({ ...first, keyword: selected.join(' '), filters: first.filters ?? {} }));
  };
  return <div className="work-tag-groups">
    {terms.size >= 2 && <div className="action-row">
      {selecting && <button type="button" className="primary-link" disabled={selected.length < 2} onClick={submit}>
        {t('搜索（{count}）', { count: selected.length })}
      </button>}
      <button type="button" className="button" onClick={() => selecting ? clearDraft() : setDraft([])}>
        {t(selecting ? '取消' : '多选标签')}
      </button>
    </div>}
    {[...groups].map(([ns, members]) => <div className="work-tag-group" key={ns}>
      {ns && <small className="muted">{t(NAMESPACE_LABELS[ns] ?? ns)}</small>}
      <div className="tag-row">{members.map((tag, index) => {
        const label = <TranslatedTag source={tag.source} label={tag.label} namespace={tag.namespace} />;
        if (selecting && tag.searchTerm) {
          const term = tag.searchTerm;
          const active = selected.includes(term);
          const next = active ? selected.filter(value => value !== term) : [...selected, term];
          const disabled = !active && ((maxTerms != null && next.length > maxTerms) ||
            (maxLength != null && next.join(' ').length > maxLength));
          return <button key={index} type="button" className={active ? 'chip active' : 'chip'}
            aria-pressed={active} disabled={disabled} onClick={() => setDraft(next)}>{label}</button>;
        }
        if (!canSearchTag(tag)) return <button type="button" className="chip" key={index}
          onClick={() => onMenu(tag)}>{label}</button>;
        return <a className="chip" key={index} href={tagHref(tag)}
          onClick={event => navigateClick(event, navigate, tagHref(tag))}
          onContextMenu={event => { event.preventDefault(); onMenu(tag); }}>{label}</a>;
      })}</div>
    </div>)}
  </div>;
}
