import React from 'react';

interface MemberSectionHeaderProps {
  label: string;
  count: number;
  className: string;
}

export const MemberSectionHeader: React.FC<MemberSectionHeaderProps> = ({ label, count, className }) => (
  <div className={className}>
    {label} · {count}
  </div>
);
