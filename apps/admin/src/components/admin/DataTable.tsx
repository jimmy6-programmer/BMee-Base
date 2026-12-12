import { ReactNode } from "react";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Search, Filter, Download } from "lucide-react";

export function TableShell({
  title,
  subtitle,
  headers,
  rows,
  filters,
  actions,
  pagination,
}: {
  title: string;
  subtitle?: string;
  headers: string[];
  rows: ReactNode[][];
  filters?: ReactNode;
  actions?: ReactNode;
  pagination?: {
    from: number;
    to: number;
    totalCount: number;
    currentPage: number;
    totalPages: number;
    onPrevious: () => void;
    onNext: () => void;
    onGoToPage: (page: number) => void;
  };
}) {
  return (
    <Card className="rounded-2xl border-border/60 shadow-[var(--shadow-soft)] overflow-hidden">
      <div className="p-5 border-b border-border flex flex-col lg:flex-row lg:items-center gap-3 justify-between">
        <div>
          <h3 className="font-serif text-lg font-semibold">{title}</h3>
          {subtitle && <p className="text-xs text-muted-foreground">{subtitle}</p>}
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <div className="relative">
            <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
            <Input
              placeholder="Search…"
              className="pl-9 h-9 w-56 rounded-xl bg-muted/60 border-transparent"
            />
          </div>
          {filters}
          <Button variant="outline" size="sm" className="rounded-xl">
            <Filter className="h-4 w-4 mr-1.5" />
            Filter
          </Button>
          <Button variant="outline" size="sm" className="rounded-xl">
            <Download className="h-4 w-4 mr-1.5" />
            Export
          </Button>
          {actions}
        </div>
      </div>
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="bg-muted/40 text-muted-foreground text-xs uppercase tracking-wider">
              {headers.map((h) => (
                <th key={h} className="text-left font-semibold px-5 py-3 whitespace-nowrap">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-border">
            {rows.map((row, i) => (
              <tr key={i} className="hover:bg-muted/30 transition-colors">
                {row.map((cell, j) => (
                  <td key={j} className="px-5 py-4 whitespace-nowrap">
                    {cell}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {pagination ? (
        <div className="p-4 border-t border-border flex items-center justify-between text-xs text-muted-foreground">
          <div>
            Showing {pagination.from}–{pagination.to} of {pagination.totalCount}
          </div>
          <div className="flex items-center gap-1">
            <Button
              size="sm"
              variant="outline"
              className="h-8 rounded-lg"
              disabled={pagination.currentPage <= 1}
              onClick={pagination.onPrevious}
            >
              Previous
            </Button>
            {Array.from({ length: pagination.totalPages }, (_, i) => i + 1).map((p) => (
              <Button
                key={p}
                size="sm"
                variant={p === pagination.currentPage ? "default" : "ghost"}
                className="h-8 w-8 rounded-lg p-0"
                onClick={() => pagination.onGoToPage(p)}
              >
                {p}
              </Button>
            ))}
            <Button
              size="sm"
              variant="outline"
              className="h-8 rounded-lg"
              disabled={pagination.currentPage >= pagination.totalPages}
              onClick={pagination.onNext}
            >
              Next
            </Button>
          </div>
        </div>
      ) : (
        <div className="p-4 border-t border-border flex items-center justify-between text-xs text-muted-foreground">
          <div>Showing 1–{rows.length} of 248</div>
          <div className="flex items-center gap-1">
            <Button size="sm" variant="outline" className="h-8 rounded-lg">
              Previous
            </Button>
            {[1, 2, 3, "…", 12].map((p, i) => (
              <Button
                key={i}
                size="sm"
                variant={p === 1 ? "default" : "ghost"}
                className="h-8 w-8 rounded-lg p-0"
              >
                {p}
              </Button>
            ))}
            <Button size="sm" variant="outline" className="h-8 rounded-lg">
              Next
            </Button>
          </div>
        </div>
      )}
    </Card>
  );
}
