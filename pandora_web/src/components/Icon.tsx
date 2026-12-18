const paths = {
  audit: 'M9 3h6v4H9zM9 5H5v16h14V5h-4M8 12h8M8 16h5',
  users: 'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2M16 3a4 4 0 0 1 0 8M22 21v-2a4 4 0 0 0-3-3.87M13 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z',
  org: 'M9 3h6v6H9zM3 15h6v6H3zM15 15h6v6h-6zM12 9v3M6 15v-3h12v3',
  matters: 'M8 3h8v4H8zM8 5H5v16h14V5h-3M8 12h8M8 16h5',
  logout: 'M9 3H4v18h5M14 8l5 4-5 4M8 12h11',
  search: 'm21 21-5-5M18 10a8 8 0 1 1-16 0 8 8 0 0 1 16 0Z',
  plus: 'M12 5v14M5 12h14',
  download: 'M12 3v12m-5-5 5 5 5-5M4 16v5h16v-5',
  upload: 'M12 16V3m-5 5 5-5 5 5M4 16v5h16v-5',
  review: 'M8 3h8v4H8zM8 5H5v16h14V5h-3m-8 8 3 3 5-5',
  receipt: 'M6 3h12v18l-3-2-3 2-3-2-3 2zM9 8h6m-6 4h6m-6 4h4',
  store: 'M4 4h16l1 5H3zM5 9v11h14V9M9 20v-6h6v6',
  gift: 'M20 12v9H4v-9M2 8h20v4H2zM12 8v13M12 8c-2.5 0-4.5-1-4.5-2.5S9 3 10.5 4.5 12 8 12 8Zm0 0c2.5 0 4.5-1 4.5-2.5S15 3 13.5 4.5 12 8 12 8Z',
  trash: 'M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7M14 10v7',
};

export function Icon({ name }: { name: keyof typeof paths }) {
  return <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={paths[name]} /></svg>;
}
