import React from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';

export const scrollSiblingShelf = (btn: HTMLButtonElement, direction: 'left' | 'right') => {
  const track = btn.parentElement?.querySelector('.spytify-shelf-track') as HTMLElement | null;
  if (!track) return;
  track.scrollBy({ left: direction === 'left' ? -680 : 680, behavior: 'smooth' });
};

export const ShelfArrows: React.FC = () => (
  <>
    <button
      type="button"
      onClick={e => scrollSiblingShelf(e.currentTarget, 'left')}
      aria-label="Scroll left"
      className="hidden sm:flex absolute left-1.5 top-[38%] -translate-y-1/2 z-30 h-9 w-9 items-center justify-center rounded-full border border-white/15 bg-black/75 text-white shadow-xl backdrop-blur-md opacity-0 pointer-events-none transition-all duration-200 group-hover/shelf:opacity-100 group-hover/shelf:pointer-events-auto hover:scale-105 hover:bg-black/90 cursor-pointer"
    >
      <ChevronLeft className="h-4 w-4" />
    </button>
    <button
      type="button"
      onClick={e => scrollSiblingShelf(e.currentTarget, 'right')}
      aria-label="Scroll right"
      className="hidden sm:flex absolute right-1.5 top-[38%] -translate-y-1/2 z-30 h-9 w-9 items-center justify-center rounded-full border border-white/15 bg-black/75 text-white shadow-xl backdrop-blur-md opacity-0 pointer-events-none transition-all duration-200 group-hover/shelf:opacity-100 group-hover/shelf:pointer-events-auto hover:scale-105 hover:bg-black/90 cursor-pointer"
    >
      <ChevronRight className="h-4 w-4" />
    </button>
  </>
);
